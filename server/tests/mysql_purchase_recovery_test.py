"""Disposable, TLS-only MySQL 8.4 proof of stable purchase recovery.

Not linked to the dealer or the game. Run only against an empty relive_probe_*
schema with an equally named, schema-scoped account on the same loopback host.
"""

import argparse
import json
import os
import re
from contextlib import contextmanager
from dataclasses import asdict, dataclass
from enum import Enum
from pathlib import Path

import mysql.connector
from mysql.connector.errorcode import ER_DUP_ENTRY
from mysql.connector.errors import IntegrityError


TABLES = (
    """CREATE TABLE probe_accounts (
        id INT PRIMARY KEY, cash INT NOT NULL CHECK(cash >= 0),
        can_purchase BOOLEAN NOT NULL DEFAULT TRUE) ENGINE=InnoDB""",
    """CREATE TABLE probe_catalog (
        id INT PRIMARY KEY, price INT NOT NULL CHECK(price > 0),
        active BOOLEAN NOT NULL DEFAULT TRUE) ENGINE=InnoDB""",
    """CREATE TABLE probe_intents (
        id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, token BINARY(16) NOT NULL UNIQUE,
        account_id INT NOT NULL, catalog_id INT NOT NULL,
        FOREIGN KEY(account_id) REFERENCES probe_accounts(id),
        FOREIGN KEY(catalog_id) REFERENCES probe_catalog(id),
        quoted_price INT NOT NULL CHECK(quoted_price > 0), cash_after INT NULL,
        CHECK(cash_after IS NULL OR cash_after >= 0),
        UNIQUE KEY intent_owner_catalog (id, account_id, catalog_id),
        UNIQUE KEY intent_owner (id, account_id)) ENGINE=InnoDB""",
    """CREATE TABLE probe_vehicles (
        id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        intent_id BIGINT UNSIGNED NOT NULL UNIQUE, account_id INT NOT NULL, catalog_id INT NOT NULL,
        FOREIGN KEY(intent_id, account_id, catalog_id) REFERENCES probe_intents(id, account_id, catalog_id))
        ENGINE=InnoDB""",
    """CREATE TABLE probe_ledger (
        id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        intent_id BIGINT UNSIGNED NOT NULL UNIQUE, account_id INT NOT NULL,
        delta INT NOT NULL CHECK(delta < 0),
        FOREIGN KEY(intent_id, account_id) REFERENCES probe_intents(id, account_id)) ENGINE=InnoDB""",
)


class PurchaseConflict(Exception):
    """No receipt is exposed when a token is bound to a different payload."""


class PurchaseUnavailable(Exception):
    """Pending purchase cannot execute under the current server rules."""


class Fault(Enum):
    BEFORE_COMMIT = "connection_closed_before_commit"
    AFTER_COMMIT = "application_reply_suppressed_after_commit"


class ReplyInterrupted(Exception):
    def __init__(self, fault):
        super().__init__(fault.value)
        self.fault = fault


@dataclass(frozen=True)
class Purchase:
    token: bytes
    account: int
    catalog: int
    quoted_price: int


@dataclass(frozen=True)
class Receipt:
    purchase_id: int
    vehicle_id: int
    ledger_id: int
    account: int
    catalog: int
    quoted_price: int
    cash_after: int


@contextmanager
def transaction(db):
    db.start_transaction(isolation_level="READ COMMITTED")
    try:
        yield
        db.commit()
    except ReplyInterrupted:
        # The deliberate fault already closed the session. InnoDB owns rollback.
        raise
    except BaseException:
        db.rollback()
        raise


def row(cursor, sql, args=()):
    cursor.execute(sql, args)
    return cursor.fetchone()


def held_intent(cursor, token):
    return row(cursor, """SELECT id,account_id,catalog_id,quoted_price,cash_after
        FROM probe_intents WHERE token=%s FOR UPDATE""", (token,))


def require_payload(intent, purchase):
    if intent is None or intent[1:4] != (purchase.account, purchase.catalog, purchase.quoted_price):
        raise PurchaseConflict("intent missing or not bound to this owner and quote")


def validate_catalog(cursor, purchase):
    offered = row(cursor, "SELECT price,active FROM probe_catalog WHERE id=%s FOR SHARE", (purchase.catalog,))
    if offered != (purchase.quoted_price, 1):
        raise PurchaseUnavailable("catalog row is no longer offered at this quote")


def open_intent(db, purchase):
    if len(purchase.token) != 16 or purchase.quoted_price <= 0:
        raise ValueError("invalid stable token or quote")
    with transaction(db):
        with db.cursor(buffered=True) as c:
            existing = held_intent(c, purchase.token)
            if existing is not None:
                require_payload(existing, purchase)
                return existing[0]
            validate_catalog(c, purchase)
            try:
                c.execute("""INSERT INTO probe_intents(token,account_id,catalog_id,quoted_price)
                    VALUES(%s,%s,%s,%s)""",
                          (purchase.token, purchase.account, purchase.catalog, purchase.quoted_price))
                return c.lastrowid
            except IntegrityError as exc:
                if exc.errno != ER_DUP_ENTRY:
                    raise
                # A distinct session created this token. Lock and compare the canonical row.
                existing = held_intent(c, purchase.token)
                require_payload(existing, purchase)
                return existing[0]


def persisted_receipt(cursor, purchase_id):
    saved = row(cursor, """SELECT p.id,v.id,l.id,p.account_id,p.catalog_id,p.quoted_price,p.cash_after
        FROM probe_intents p JOIN probe_vehicles v ON v.intent_id=p.id
        JOIN probe_ledger l ON l.intent_id=p.id WHERE p.id=%s AND p.cash_after IS NOT NULL""", (purchase_id,))
    if saved is None:
        raise RuntimeError("committed intent is missing its atomic receipt")
    return Receipt(*saved)


def confirm(db, purchase, fault=None):
    with transaction(db):
        with db.cursor(buffered=True) as c:
            intent = held_intent(c, purchase.token)
            require_payload(intent, purchase)
            purchase_id = intent[0]
            if intent[4] is not None:
                return persisted_receipt(c, purchase_id)

            # Only PENDING intents re-evaluate eligibility and current authoritative price.
            validate_catalog(c, purchase)
            c.execute("""UPDATE probe_accounts SET cash=cash-%s
                WHERE id=%s AND cash>=%s AND can_purchase=TRUE""",
                      (purchase.quoted_price, purchase.account, purchase.quoted_price))
            if c.rowcount != 1:
                raise PurchaseUnavailable("purchase permission or funds changed")
            cash_after, = row(c, "SELECT cash FROM probe_accounts WHERE id=%s", (purchase.account,))
            c.execute("INSERT INTO probe_vehicles(intent_id,account_id,catalog_id) VALUES(%s,%s,%s)",
                      (purchase_id, purchase.account, purchase.catalog))
            c.execute("INSERT INTO probe_ledger(intent_id,account_id,delta) VALUES(%s,%s,%s)",
                      (purchase_id, purchase.account, -purchase.quoted_price))
            c.execute("UPDATE probe_intents SET cash_after=%s WHERE id=%s AND cash_after IS NULL",
                      (cash_after, purchase_id))
            if c.rowcount != 1:
                raise RuntimeError("pending receipt changed unexpectedly")
            receipt = persisted_receipt(c, purchase_id)

        if fault is Fault.BEFORE_COMMIT:
            db.close()  # No application ROLLBACK and no COMMIT were sent.
            raise ReplyInterrupted(fault)

    if fault is Fault.AFTER_COMMIT:
        db.close()  # COMMIT completed; the application acknowledgement is deliberately lost.
        raise ReplyInterrupted(fault)
    return receipt


def snapshot(db, purchase):
    with db.cursor(buffered=True) as c:
        return row(c, """SELECT a.cash,p.cash_after,
            (SELECT COUNT(*) FROM probe_vehicles v WHERE v.intent_id=p.id),
            (SELECT COUNT(*) FROM probe_ledger l WHERE l.intent_id=p.id),
            (SELECT COALESCE(SUM(l.delta),0) FROM probe_ledger l WHERE l.intent_id=p.id)
            FROM probe_intents p JOIN probe_accounts a ON a.id=p.account_id WHERE p.token=%s""", (purchase.token,))


def rejects(exc_type, operation):
    try:
        operation()
    except exc_type:
        return True
    return False


def run(connect):
    checks = []

    def check(condition, label):
        if not condition:
            raise RuntimeError(f"FAIL: {label}")
        checks.append(label)

    before = Purchase(bytes.fromhex("00000000000000000000000000000001"), 1, 10, 1000)
    after = Purchase(bytes.fromhex("00000000000000000000000000000002"), 2, 10, 1000)
    with connect() as keeper:
        with keeper.cursor(buffered=True) as c:
            version, secure, engine = row(c, "SELECT VERSION(),@@require_secure_transport,@@default_storage_engine")
            tls = row(c, "SHOW SESSION STATUS LIKE 'Ssl_version'")[1]
            check(version.startswith("8.4.") and secure == 1 and tls == "TLSv1.3",
                  "real MySQL 8.4 and required, verified TLS 1.3")
            check(engine.upper() == "INNODB", "fixture uses InnoDB")
            empty, = row(c, "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE()")
            if empty != 0:
                raise ValueError("probe needs a new, entirely empty disposable schema")
            for ddl in TABLES:
                c.execute(ddl)
            c.executemany("INSERT INTO probe_accounts(id,cash) VALUES(%s,%s)", ((1, 5000), (2, 5000)))
            c.executemany("INSERT INTO probe_catalog(id,price) VALUES(%s,%s)", ((10, 1000), (20, 1000)))
        before_id, after_id = open_intent(keeper, before), open_intent(keeper, after)
        check(before_id != after_id, "two unrelated durable intents committed before either fault")
        check(snapshot(keeper, before) == snapshot(keeper, after) == (5000, None, 0, 0, 0),
              "pending intents grant and debit nothing")

    def faulted(purchase, fault):
        with connect() as db:
            writer_id = db.connection_id
            try:
                confirm(db, purchase, fault)
            except ReplyInterrupted as exc:
                check(exc.fault is fault, fault.value)
                return writer_id
            raise RuntimeError("fault injection did not interrupt the reply")

    writer_a = faulted(before, Fault.BEFORE_COMMIT)
    with connect() as retry_a:
        check(retry_a.connection_id != writer_a, "precommit recovery uses a different MySQL session")
        check(snapshot(retry_a, before) == (5000, None, 0, 0, 0), "connection loss rolled back debit, vehicle, ledger and receipt")
        check(open_intent(retry_a, before) == before_id, "reopening the same token returns the original durable intent")
        with retry_a.cursor() as c:
            c.execute("UPDATE probe_accounts SET can_purchase=FALSE WHERE id=%s", (before.account,))
        check(rejects(PurchaseUnavailable, lambda: confirm(retry_a, before)),
              "retry of a pending purchase rechecks eligibility")
        check(snapshot(retry_a, before) == (5000, None, 0, 0, 0),
              "ineligible pending retry has no effects")
        with retry_a.cursor() as c:
            c.execute("UPDATE probe_accounts SET can_purchase=TRUE WHERE id=%s", (before.account,))
        receipt_a = confirm(retry_a, before)
        check(receipt_a.purchase_id == before_id and receipt_a.cash_after == 4000,
              "eligible retry commits original intent once")
        check(snapshot(retry_a, before) == (4000, 4000, 1, 1, -1000),
              "precommit recovery: 5000 -> 4000, one vehicle and one debit")

    writer_b = faulted(after, Fault.AFTER_COMMIT)
    with connect() as retry_b:
        check(retry_b.connection_id != writer_b, "postcommit recovery uses a different MySQL session")
        check(snapshot(retry_b, after) == (4000, 4000, 1, 1, -1000),
              "lost application acknowledgement left one complete committed purchase")
        with retry_b.cursor(buffered=True) as c:
            receipt_b = persisted_receipt(c, after_id)
            c.execute("UPDATE probe_accounts SET can_purchase=FALSE WHERE id=%s", (after.account,))
            c.execute("UPDATE probe_catalog SET active=FALSE,price=1500 WHERE id=%s", (after.catalog,))
        check(open_intent(retry_b, after) == after_id, "same token still names the committed intent")
        check(confirm(retry_b, after) == receipt_b, "committed replay returns the identical receipt without rechecking current eligibility/price")

        wrong_owner = Purchase(after.token, before.account, after.catalog, after.quoted_price)
        wrong_catalog = Purchase(after.token, after.account, 20, after.quoted_price)
        wrong_price = Purchase(after.token, after.account, after.catalog, 1500)
        for label, mismatch in (("owner", wrong_owner), ("canonical row", wrong_catalog), ("price", wrong_price)):
            check(rejects(PurchaseConflict, lambda: open_intent(retry_b, mismatch)),
                  f"changed {label} cannot create or reopen this token")
            check(rejects(PurchaseConflict, lambda: confirm(retry_b, mismatch)),
                  f"changed {label} cannot confirm or read this receipt")
        check(snapshot(retry_b, before) == snapshot(retry_b, after) == (4000, 4000, 1, 1, -1000),
              "replays and rejected payloads do not grant or debit again")
        with retry_b.cursor(buffered=True) as c:
            counts = tuple(row(c, f"SELECT COUNT(*) FROM {table}")[0]
                           for table in ("probe_intents", "probe_vehicles", "probe_ledger"))
            check(counts == (2, 2, 2), "exactly two intended purchases, vehicle grants and debit ledger entries")
    return {"status": "PASS", "mysql": version, "tls": tls, "checks": len(checks), "assertions": checks,
            "before_commit_retry_receipt": asdict(receipt_a), "after_commit_replay_receipt": asdict(receipt_b),
            "scope": "disposable MySQL only; no dealer/UI/server integration or live deployment"}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--port", type=int, required=True)
    cli.add_argument("--database", required=True)
    cli.add_argument("--user", required=True)
    cli.add_argument("--tls-ca", type=Path, required=True)
    cli.add_argument("--report", type=Path)
    args = cli.parse_args()
    allowed = re.compile(r"relive_probe_[a-z0-9_]{1,18}\Z")
    if not allowed.fullmatch(args.database) or not allowed.fullmatch(args.user):
        cli.error("database and user must be named relive_probe_*; no existing game schema")
    if not (1 <= args.port <= 65535 and args.tls_ca.is_file()):
        cli.error("a valid loopback port and TLS CA file are required")
    password = os.environ.get("RELIVE_MYSQL_PROBE_PASSWORD")
    if not password:
        cli.error("set RELIVE_MYSQL_PROBE_PASSWORD in the environment")

    def connect():
        return mysql.connector.connect(host="127.0.0.1", port=args.port, database=args.database,
                                       user=args.user, password=password, connection_timeout=5, autocommit=True,
                                       ssl_ca=str(args.tls_ca), ssl_verify_cert=True, ssl_verify_identity=True,
                                       ssl_disabled=False, tls_versions=["TLSv1.3"], use_pure=True)

    encoded = json.dumps(run(connect), indent=2) + "\n"
    if args.report:
        with args.report.open("x", encoding="utf-8") as report:  # Do not overwrite a prior report.
            report.write(encoded)
    print(encoded, end="")


if __name__ == "__main__":
    main()
