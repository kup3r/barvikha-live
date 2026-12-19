"""Offline, one-way ReLive schema-6 snapshot import. Does not change the game server."""
from __future__ import annotations

import argparse
from collections import defaultdict
from contextlib import closing, contextmanager
from getpass import getpass
import hashlib
import ipaddress
import math
import os
from pathlib import Path
import re
import sqlite3
import struct
import sys
from typing import NamedTuple


SCHEMA = Path(__file__).resolve().parent / "mysql" / "schema6.sqlite.sql"
BATCH = 500
I64_MAX = (1 << 63) - 1
SYSTEM_DATABASES = {"mysql", "information_schema", "performance_schema", "sys"}


class MigrationError(Exception):
    pass


class Table(NamedTuple):
    ddl: str
    columns: tuple[tuple, ...]
    fks: tuple[tuple, ...]
    indexes: tuple[tuple, ...]

    @property
    def names(self):
        return tuple(row[1] for row in self.columns)

    @property
    def pk(self):
        return tuple(row[1] for row in sorted(self.columns, key=lambda c: c[5]) if row[5])


def ident(name):
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,63}", name):
        raise MigrationError("Unsupported database identifier.")
    return f"`{name}`"


def shape(db, name, ddl):
    pragma = lambda what: tuple(db.execute(f"PRAGMA {what}({ident(name)})"))
    fks = tuple(sorted(pragma("foreign_key_list")))
    keys = []
    for _, index, unique, _, partial in pragma("index_list"):
        names = tuple(row[2] for row in db.execute(f"PRAGMA index_info({ident(index)})"))
        keys.append((tuple(n or "" for n in names), unique, partial))
    return Table(ddl, pragma("table_xinfo"), fks, tuple(sorted(keys)))


def canonical_schema():
    with closing(sqlite3.connect(":memory:")) as db:
        db.executescript(SCHEMA.read_text(encoding="utf-8"))
        ddl = tuple(db.execute("SELECT name,sql FROM sqlite_master WHERE type='table' AND name NOT GLOB 'sqlite_*' ORDER BY rowid"))
        indexes = tuple(sql for (sql,) in db.execute("SELECT sql FROM sqlite_master WHERE type='index' AND sql IS NOT NULL ORDER BY rowid"))
        return {name: shape(db, name, sql) for name, sql in ddl}, indexes


def snapshot_identity(path):
    for suffix in ("-wal", "-shm", "-journal"):
        if Path(str(path) + suffix).exists():
            raise MigrationError("Use a standalone SQLite backup without journal/WAL sidecar files.")
    s = path.stat()
    return s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns


@contextmanager
def open_snapshot(path):
    path = path.resolve(strict=True)
    if not path.is_file():
        raise MigrationError("The SQLite snapshot must be a regular file.")
    signature = snapshot_identity(path)
    # The required input is a finished standalone backup, not a live database.
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        yield db, lambda: require_unchanged(path, signature)


def require_unchanged(path, signature):
    if snapshot_identity(path) != signature:
        raise MigrationError("The input snapshot changed during verification. Import not committed.")


def expressions(ddl):
    """Split recognized declarations in the bundled schema, never user input."""
    body = ddl[ddl.index("(") + 1 : ddl.rindex(")")]
    level = start = 0
    quoted = False
    for i, c in enumerate(body):
        if c == "'":
            quoted = not quoted
        elif not quoted:
            if c == "(":
                level += 1
            elif c == ")":
                level -= 1
            elif c == "," and level == 0:
                yield body[start:i].strip()
                start = i + 1
    yield body[start:].strip()


def quoted_names(expression, names):
    return re.sub(r"'(?:''|[^'])*'|[A-Za-z_][A-Za-z0-9_]*",
                  lambda match: ident(match[0]) if match[0] in names else match[0], expression)


def mysql_ddl(name, table, next_id):
    fields = []
    for definition in expressions(table.ddl):
        if re.match(r"(PRIMARY KEY|UNIQUE|FOREIGN KEY)\(", definition):
            if definition.startswith("UNIQUE"):
                fields.append(quoted_names(definition, table.names))
            continue  # PK and foreign keys come from verified PRAGMA metadata.
        match = re.fullmatch(r"([a-z_]+) (INTEGER|REAL|TEXT)(?: (.*))?", definition)
        if not match:
            raise MigrationError(f"Unsupported bundled definition for {name}.")
        column, kind, rest = match.groups()
        rest = rest or ""
        rest = re.sub(r"\bREFERENCES [a-z_]+\([a-z_]+\)(?: ON DELETE CASCADE)?", "", rest)
        rest = rest.replace("PRIMARY KEY", "").replace("AUTOINCREMENT", "AUTO_INCREMENT")
        rest = quoted_names(rest.strip(), table.names)
        field_type = {"INTEGER": "BIGINT", "REAL": "DOUBLE", "TEXT": "VARBINARY(2048)"}[kind]
        fields.append(f"{ident(column)} {field_type} {rest}".rstrip())
    fields.append("PRIMARY KEY(" + ",".join(map(ident, table.pk)) + ")")
    for rows in fk_groups(table):
        parent = rows[0][2]
        local_columns = ",".join(ident(row[3]) for row in rows)
        remote_columns = ",".join(ident(row[4]) for row in rows)
        update, delete = rows[0][5:7]
        if update != "NO ACTION" or delete not in ("NO ACTION", "CASCADE"):
            raise MigrationError(f"Unsupported foreign key action for {name}.")
        fields.append(f"FOREIGN KEY({local_columns}) REFERENCES {ident(parent)}({remote_columns}) ON DELETE {delete}")
    seed = f" AUTO_INCREMENT={next_id}" if next_id is not None else ""
    return f"CREATE TABLE {ident(name)} ({','.join(fields)}) ENGINE=InnoDB{seed}"


def mysql_index(sql):
    match = re.fullmatch(r"CREATE INDEX ([a-z_]+) ON ([a-z_]+)\(([a-z_,]+)\)", sql)
    if not match:
        raise MigrationError("Unsupported index in bundled schema.")
    name, table, columns = match.groups()
    return f"CREATE INDEX {ident(name)} ON {ident(table)} ({','.join(map(ident, columns.split(',')))})"


def fk_groups(table):
    groups = defaultdict(list)
    for row in table.fks:
        groups[row[0]].append(row)
    return groups.values()


def source_rows(db, name, table):
    columns = ",".join(map(ident, table.names))
    ordering = ",".join(map(ident, table.pk))
    return db.execute(f"SELECT {columns} FROM {ident(name)} ORDER BY {ordering}")


def normalize(row, name, table):
    prepared = []
    for val, column in zip(row, table.columns, strict=True):
        if val is None:
            prepared.append(None)
            continue
        kind = column[2]
        if kind == "INTEGER" and type(val) is int:
            prepared.append(val)
        elif kind == "REAL" and type(val) is float and math.isfinite(val):
            prepared.append(val)
        elif kind == "TEXT" and type(val) is str:
            encoded = val.encode("utf-8")
            if len(encoded) > 2048:
                raise MigrationError(f"Text exceeds the supported 2048 UTF-8 bytes in {name}.{column[1]}.")
            prepared.append(encoded)
        else:
            raise MigrationError(f"Unsupported SQLite value type in {name}.{column[1]}.")
    return tuple(prepared)


def inspect_source(db, tables):
    if db.execute("PRAGMA user_version").fetchone() != (6,):
        raise MigrationError("Expected a ReLive SQLite snapshot with schema version 6.")
    if db.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
        raise MigrationError("SQLite integrity check failed.")
    actual = {name: (kind, sql) for kind, name, sql in db.execute(
        "SELECT type,name,sql FROM sqlite_master WHERE name NOT GLOB 'sqlite_*' AND type!='index'")}
    if set(actual) != set(tables) or any(kind != "table" for kind, _ in actual.values()):
        raise MigrationError("Unexpected/missing SQLite schema objects; no tables will be skipped.")
    for name, expected in tables.items():
        observed = shape(db, name, actual[name][1])
        if observed[1:] != expected[1:]:
            raise MigrationError(f"Unexpected columns, indexes or foreign keys in {name}.")
    if db.execute("PRAGMA foreign_key_check").fetchone() is not None:
        raise MigrationError("SQLite foreign-key check failed.")
    sequences = dict(db.execute("SELECT name,seq FROM sqlite_sequence"))
    autoincrement = {name for name, table in tables.items() if "AUTOINCREMENT" in table.ddl}
    if not set(sequences).issubset(autoincrement):
        raise MigrationError("Unexpected SQLite sequence.")
    counts, next_ids = {}, {}
    for name, table in tables.items():
        counts[name] = 0
        for row in source_rows(db, name, table):
            normalize(row, name, table)
            counts[name] += 1
        if name in autoincrement:
            high = db.execute(f"SELECT COALESCE(MAX(id),0) FROM {ident(name)}").fetchone()[0]
            sequence = sequences.get(name, 0)
            if type(sequence) is not int or sequence < 0 or max(high, sequence) >= I64_MAX:
                raise MigrationError(f"Invalid or exhausted SQLite sequence in {name}.")
            next_ids[name] = max(0, high, sequence) + 1
    return counts, next_ids


def difference(a, b):
    if len(a) != len(b):
        return True
    for x, y in zip(a, b):
        if type(x) is not type(y):
            return True
        if type(x) is float:
            if struct.pack(">d", x) != struct.pack(">d", y):
                return True
        elif x != y:
            return True
    return False


def verify_tables(target, stream_cursor, db, tables, counts):
    for name, table in tables.items():
        columns = ",".join(map(ident, table.names))
        order = ",".join(map(ident, table.pk))
        with target.cursor(stream_cursor) as cursor:
            cursor.execute(f"SELECT {columns} FROM {ident(name)} ORDER BY {order}")
            seen = 0
            for row in source_rows(db, name, table):
                actual = cursor.fetchone()
                if actual is None or difference(normalize(row, name, table), actual):
                    raise MigrationError(f"Exact read-back failed in {name}, source row {seen + 1}.")
                seen += 1
            if cursor.fetchone() is not None or seen != counts[name]:
                raise MigrationError(f"Row count mismatch in {name}.")
    with target.cursor() as cursor:
        for name, table in tables.items():
            for specs in fk_groups(table):
                join = " AND ".join(f"c.{ident(row[3])}=p.{ident(row[4])}" for row in specs)
                present = " AND ".join(f"c.{ident(row[3])} IS NOT NULL" for row in specs)
                cursor.execute(
                    f"SELECT 1 FROM {ident(name)} c LEFT JOIN {ident(specs[0][2])} p ON {join} "
                    f"WHERE {present} AND p.{ident(specs[0][4])} IS NULL LIMIT 1")
                if cursor.fetchone() is not None:
                    raise MigrationError(f"Target foreign-key check failed in {name}.")


def load(target, stream_cursor, db, tables, indexes, counts, next_ids, unchanged, database):
    lockname = "relive_sqlite6_" + hashlib.sha256(database.encode()).hexdigest()[:40]
    with target.cursor() as cursor:
        cursor.execute("SELECT DATABASE(),GET_LOCK(%s,0)", (lockname,))
        if cursor.fetchone() != (database, 1):
            raise MigrationError("Wrong database or another importer already holds the lock.")
        cursor.execute(
            "SELECT (SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE())"
            "+(SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA=DATABASE())"
            "+(SELECT COUNT(*) FROM information_schema.EVENTS WHERE EVENT_SCHEMA=DATABASE())")
        if cursor.fetchone() != (0,):
            raise MigrationError("MySQL target is not empty. Nothing was overwritten.")
        cursor.execute("SET SESSION sql_mode='STRICT_ALL_TABLES,NO_AUTO_VALUE_ON_ZERO,NO_ENGINE_SUBSTITUTION'")
        cursor.execute("SET SESSION auto_increment_increment=1,auto_increment_offset=1")
        cursor.execute("SET SESSION foreign_key_checks=0")
        unchanged()
        # DDL autocommits on MySQL. Never drop or overwrite target objects on error.
        for name, table in tables.items():
            cursor.execute(mysql_ddl(name, table, next_ids.get(name)))
        for index in indexes:
            cursor.execute(mysql_index(index))
    target.begin()
    try:
        with target.cursor() as cursor:
            for name, table in tables.items():
                columns = ",".join(map(ident, table.names))
                arguments = ",".join(["%s"] * len(table.names))
                sql = f"INSERT INTO {ident(name)} ({columns}) VALUES({arguments})"
                source = source_rows(db, name, table)
                while batch := source.fetchmany(BATCH):
                    cursor.executemany(sql, [normalize(row, name, table) for row in batch])
            cursor.execute("SET SESSION foreign_key_checks=1")
        verify_tables(target, stream_cursor, db, tables, counts)
        unchanged()
        target.commit()
    except BaseException:
        target.rollback()
        raise


def connect(args):
    try:
        import pymysql
    except ImportError:
        raise MigrationError("Install PyMySQL as described in MYSQL_MIGRATION.md.") from None
    db_name = args.mysql_database or ""
    if not re.fullmatch(r"[A-Za-z0-9_]{1,64}", db_name) or db_name.casefold() in SYSTEM_DATABASES or not args.mysql_user:
        raise MigrationError("Specify a separate target database and migration user.")
    try:
        loopback = ipaddress.ip_address(args.mysql_host).is_loopback
    except ValueError:
        loopback = False
    if not args.mysql_socket and not loopback and not args.mysql_tls_ca:
        raise MigrationError("Non-loopback MySQL requires --mysql-tls-ca with hostname verification.")
    if args.mysql_socket and args.mysql_tls_ca:
        raise MigrationError("Choose a Unix socket or a TLS connection, not both.")
    if not 1 <= args.mysql_port <= 65535:
        raise MigrationError("Invalid MySQL port.")
    if args.password_env:
        if args.password_env not in os.environ:
            raise MigrationError("The requested password environment variable is not set.")
        password = os.environ[args.password_env]
    else:
        if not sys.stdin.isatty():
            raise MigrationError("Use an interactive password prompt or --password-env.")
        password = getpass("MySQL password: ")
    tls = ({"ssl_ca": args.mysql_tls_ca, "ssl_verify_cert": True, "ssl_verify_identity": True}
           if args.mysql_tls_ca else {})
    # PyMySQL 1.1 can otherwise fall back if the server advertises no TLS.
    # Reject before its authentication response, not after credentials were sent.
    class RequiredTLSConnection(pymysql.connections.Connection):
        def _request_authentication(self):
            if not self.server_capabilities & pymysql.constants.CLIENT.SSL:
                raise MigrationError("MySQL server does not advertise TLS. Authentication was not sent.")
            return super()._request_authentication()

    connector = RequiredTLSConnection if tls else pymysql.connect
    connection = connector(
        host=args.mysql_host, port=args.mysql_port, unix_socket=args.mysql_socket,
        user=args.mysql_user, password=password, database=db_name, charset="utf8mb4",
        binary_prefix=True, autocommit=True, connect_timeout=10, **tls)
    return connection, pymysql.cursors.SSCursor


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sqlite", required=True, type=Path)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--check-source", action="store_true", help="Validate SQLite without connecting to MySQL.")
    modes.add_argument("--apply", action="store_true", help="Import into an existing completely empty MySQL database.")
    parser.add_argument("--mysql-host", default="127.0.0.1")
    parser.add_argument("--mysql-port", default=3306, type=int)
    parser.add_argument("--mysql-socket")
    parser.add_argument("--mysql-database")
    parser.add_argument("--mysql-user")
    parser.add_argument("--mysql-tls-ca")
    parser.add_argument("--password-env", metavar="ENV_VAR")
    args = parser.parse_args(argv)
    try:
        tables, indexes = canonical_schema()
        with open_snapshot(args.sqlite) as (db, unchanged):
            counts, seeds = inspect_source(db, tables)
            unchanged()
            if args.apply:
                connection, streaming_cursor = connect(args)
                with closing(connection):
                    load(connection, streaming_cursor, db, tables, indexes, counts, seeds, unchanged, args.mysql_database)
            print(f"{len(tables)} tables; {sum(counts.values())} rows "
                  + ("imported and verified exactly." if args.apply else "validated in the SQLite snapshot."))
            for name, count in counts.items():
                print(f"  {name}: {count}")
        return 0
    except MigrationError as error:
        print(f"Migration stopped: {error}", file=sys.stderr)
    except KeyboardInterrupt:
        print("Migration interrupted; MySQL table definitions may remain. Check the isolated target.", file=sys.stderr)
    except Exception as error:
        # Connector messages may echo column values from private data. Never print them.
        code = error.args[0] if error.args and type(error.args[0]) is int else None
        suffix = f", code {code}" if code is not None else ""
        print(f"Migration did not complete ({type(error).__name__}{suffix}). "
              "Check the isolated target before retrying; schemas may remain.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
