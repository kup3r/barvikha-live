"""No DB needed; integration can invoke the same CLI on a disposable MySQL import."""
import contextlib
import io
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_mysql_readiness as readiness


class MetadataConnection:
    def __init__(self, schema):
        self.calls = []
        self.closed = False
        self.failure = None
        self.rows = {
            readiness.SERVER_SQL: [("relive_test", "8.4.13", "MySQL Community Server - GPL", 1, 1)],
            readiness.TABLES_SQL: [(name, "BASE TABLE", "InnoDB") for name in schema],
            readiness.COLUMNS_SQL: [
                (name, column[1], "NO" if column[3] or column[5] else "YES")
                for name, shape in schema.items()
                for column in shape.columns
            ],
            readiness.KEYS_SQL: [
                (name, str(index), 0, offset, col, None, None)
                for name, shape in schema.items()
                for index, key in enumerate(sorted(readiness.expected_unique_keys(shape)))
                for offset, col in enumerate(key, 1)
            ],
        }

    @contextlib.contextmanager
    def cursor(self):
        yield self

    def execute(self, query, parameters):
        # These are the only accepted read-only statements in the fixture.
        if not query.lstrip().startswith("SELECT ") or query not in self.rows:
            raise AssertionError(f"Unexpected statement: {query}")
        self.calls.append((query, parameters))
        if query == self.failure:
            raise ValueError("PASSWORD_CANARY")
        self.statement = query

    def fetchall(self):
        return reversed(self.rows[self.statement])

    def close(self):
        self.closed = True


class ReadinessTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema, _ = readiness.canonical_schema()

    def setUp(self):
        self.connection = MetadataConnection(self.schema)

    def verify(self):
        return readiness.verify(self.connection, "relive_test", self.schema)

    def assert_blocked(self, pattern):
        with self.assertRaisesRegex(readiness.PreflightError, pattern):
            self.verify()

    def alter_key(self, table, column, transform):
        rows = self.connection.rows[readiness.KEYS_SQL]
        targets = [i for i, row in enumerate(rows) if row[0] == table and row[4] == column]
        self.assertTrue(targets)
        for i in targets:
            rows[i] = transform(*rows[i])

    def test_nominal_metadata_only(self):
        self.assertEqual(self.verify(), ("8.4.13", 32, 42))
        self.assertEqual(
            self.connection.calls,
            [(readiness.SERVER_SQL, ())] + [
                (q, ("relive_test",)) for q in
                (readiness.TABLES_SQL, readiness.COLUMNS_SQL, readiness.KEYS_SQL)
            ],
        )

    def test_wrong_database_stops_before_schema_scan(self):
        self.connection.rows[readiness.SERVER_SQL] = [("other", "8.4.13", "MySQL", 1, 1)]
        self.assert_blocked("server identity")
        self.assertEqual(len(self.connection.calls), 1)

    def test_wrong_version_and_fork(self):
        for version, comment in (("8.0.42", "MySQL"), ("8.4.13", "Percona Server")):
            with self.subTest(version=version, comment=comment):
                self.connection.rows[readiness.SERVER_SQL] = [("relive_test", version, comment, 1, 1)]
                self.assert_blocked("Oracle MySQL 8.4")

    def test_disabled_foreign_checks(self):
        for session, global_ in ((1, 0), (0, 1)):
            self.connection.rows[readiness.SERVER_SQL] = [("relive_test", "8.4.13", "MySQL", session, global_)]
            self.assert_blocked("foreign_key_checks")

    def test_wrong_table_type_or_engine(self):
        for kind, engine in (("BASE TABLE", "MyISAM"), ("VIEW", None)):
            self.connection.rows[readiness.TABLES_SQL][0] = ("accounts", kind, engine)
            self.assert_blocked("accounts is not an InnoDB base table")

    def test_missing_table(self):
        self.connection.rows[readiness.TABLES_SQL].pop()
        self.assert_blocked("exactly 32")

    def test_missing_critical_column(self):
        rows = self.connection.rows[readiness.COLUMNS_SQL]
        rows.remove(("accounts", "login_key", "NO"))
        self.assert_blocked("wrong set of columns in accounts")

    def test_nullable_idempotence_key(self):
        rows = self.connection.rows[readiness.COLUMNS_SQL]
        i = rows.index(("wallet_ledger", "operation_key", "NO"))
        rows[i] = ("wallet_ledger", "operation_key", "YES")
        self.assert_blocked("wallet_ledger.operation_key permits NULL")

    def test_prefix_unique_does_not_pass(self):
        self.alter_key("accounts", "login_key", lambda a, b, c, d, e, f, g: (a, b, c, d, e, 8, g))
        self.assert_blocked("accounts requires a full unique index on \\(login_key\\)")

    def test_wrong_composite_key_order(self):
        rows = self.connection.rows[readiness.KEYS_SQL]
        for i, (a, b, c, d, e, f, g) in enumerate(rows):
            if a == "bank_ledger" and e in {"account_id", "operation_key"}:
                rows[i] = (a, b, c, 3 - d, e, f, g)
        self.assert_blocked("bank_ledger requires a full unique index on \\(account_id, operation_key\\)")

    def test_nonunique_cannot_replace_promo_claim_key(self):
        self.alter_key("promo_claims", "promo_id", lambda a, b, c, d, e, f, g: (a, b, 1, d, e, f, g))
        self.assert_blocked("promo_claims requires a full unique index")

    def test_expression_cannot_replace_family_key(self):
        self.alter_key("family_members", "family_id", lambda a, b, c, d, e, f, g: (a, b, c, d, None, f, "(family_id+0)"))
        self.assert_blocked("family_members requires a full unique index on \\(family_id, account_id\\)")

    def test_cli_sanitizes_driver_error_and_closes(self):
        self.connection.failure = readiness.KEYS_SQL
        with patch.object(readiness, "connect", return_value=(self.connection, None)):
            output = io.StringIO()
            with contextlib.redirect_stderr(output):
                status = readiness.main(["--mysql-database", "relive_test", "--mysql-user", "qa"])
        self.assertEqual(status, 1)
        self.assertTrue(self.connection.closed)
        self.assertIn("unique keys: metadata query unavailable", output.getvalue())
        self.assertNotIn("PASSWORD_CANARY", output.getvalue())


if __name__ == "__main__":
    unittest.main()
