"""Offline tests; no MySQL service is contacted here."""
import hashlib
from pathlib import Path
import re
import sqlite3
import tempfile
import unittest

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from migrate_sqlite_to_mysql import (  # noqa: E402
    SCHEMA, MigrationError, canonical_schema, difference, inspect_source, mysql_ddl,
    normalize, open_snapshot,
)


class MigrationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.source = Path(self.tmp.name) / "snapshot with spaces.sqlite3"
        self.tables, self.indexes = canonical_schema()
        with sqlite3.connect(self.source) as db:
            db.executescript(SCHEMA.read_text(encoding="utf-8"))
            db.execute("PRAGMA user_version=6")
            db.execute("PRAGMA foreign_keys=ON")
            db.execute(
                "INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) "
                "VALUES(8,'8','8','$fixture-not-a-real-hash','',0,123,456)"
            )
            db.execute("UPDATE sqlite_sequence SET seq=42 WHERE name='accounts'")
            db.execute("INSERT INTO families VALUES(3,'test','d2e5f1f2',8,123)")
            db.execute("INSERT INTO family_members VALUES(8,3,123)")

    def measure(self):
        with open_snapshot(self.source) as (db, unchanged):
            result = inspect_source(db, self.tables)
            unchanged()
            return result

    def test_expected_schema_matches_game_definitions(self):
        root = SCHEMA.parent.parent
        pawn = "\n".join((root / name).read_text(encoding="utf-8")
                         for name in ("gamemodes/barviha.pwn", "include/bv_family.inc"))
        ddl = {line.replace(" IF NOT EXISTS", "") for line in re.findall(
            r'"(CREATE (?:TABLE|INDEX) (?:IF NOT EXISTS )?[a-z_]+[^"\n]*)"', pawn)}
        expected = {statement.strip().rstrip(";") for statement in SCHEMA.read_text(encoding="utf-8").splitlines()
                    if statement.startswith("CREATE ")}
        self.assertEqual(ddl, expected)
        self.assertEqual(len(self.tables), 32)

    def test_snapshot_counts_sequences_and_immutability(self):
        before = hashlib.sha256(self.source.read_bytes()).digest()
        counts, seeds = self.measure()
        self.assertEqual({name: count for name, count in counts.items() if count},
                         {"accounts": 1, "families": 1, "family_members": 1})
        self.assertEqual(seeds["accounts"], 43)
        self.assertEqual(seeds["families"], 4)
        self.assertEqual(before, hashlib.sha256(self.source.read_bytes()).digest())
        self.assertEqual(list(self.source.parent.iterdir()), [self.source])

    def test_rejects_new_table_and_wrong_version(self):
        with sqlite3.connect(self.source) as db:
            db.execute("PRAGMA user_version=5")
        with self.assertRaisesRegex(MigrationError, "version 6"):
            self.measure()
        with sqlite3.connect(self.source) as db:
            db.execute("PRAGMA user_version=6")
            db.execute("CREATE TABLE sqliteXunexpected(value TEXT)")
        with self.assertRaisesRegex(MigrationError, "Unexpected/missing"):
            self.measure()

    def test_rejects_companion_journal(self):
        Path(str(self.source) + "-wal").touch()
        with self.assertRaisesRegex(MigrationError, "sidecar"):
            self.measure()

    def test_rejects_orphan_before_target(self):
        with sqlite3.connect(self.source) as db:
            db.execute("UPDATE family_members SET account_id=99")
        with self.assertRaisesRegex(MigrationError, "foreign-key check failed"):
            self.measure()

    def test_rejects_changed_metadata_and_oversized_value(self):
        with sqlite3.connect(self.source) as db:
            db.execute("UPDATE accounts SET password_hash=?", ("x" * 2049,))
        with self.assertRaisesRegex(MigrationError, "2048 UTF-8 bytes"):
            self.measure()
        with open_snapshot(self.source) as (_, unchanged):
            self.source.touch()
            with self.assertRaisesRegex(MigrationError, "changed"):
                unchanged()

    def test_binary_text_and_exact_numeric_compare(self):
        row = normalize(("  кириллица  ", 2, 3), "server_security", self.tables["server_security"])
        self.assertEqual(row, ("  кириллица  ".encode("utf-8"), 2, 3))
        self.assertFalse(difference((b"a", 17, 0.5, None), (b"a", 17, 0.5, None)))
        self.assertTrue(difference((b"a ",), (b"a",)))
        self.assertTrue(difference((0.0,), (-0.0,)))
        self.assertTrue(difference((1,), (1.0,)))

    def test_translation_has_binary_types_constraints_and_sequences(self):
        accounts = mysql_ddl("accounts", self.tables["accounts"], 43)
        self.assertIn("VARBINARY(2048)", accounts)
        self.assertIn("ENGINE=InnoDB AUTO_INCREMENT=43", accounts)
        family = mysql_ddl("families", self.tables["families"], 4)
        self.assertIn("FOREIGN KEY(`id`,`leader_account_id`) REFERENCES `family_members`(`family_id`,`account_id`)", family)
        self.assertNotIn("DEFERRABLE", family)
        self.assertIn("CHECK(`rank` BETWEEN 1 AND 6)",
                      mysql_ddl("organisation_members", self.tables["organisation_members"], None))


if __name__ == "__main__":
    unittest.main()
