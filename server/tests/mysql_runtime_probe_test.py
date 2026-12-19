"""Local runner guard tests; do not connect to MySQL or start open.mp."""
from pathlib import Path
import hashlib
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mysql_runtime_probe import EXPECTED_CHECKS, ProbeError, fixture, report_from_log, verify_artifact


SCHEMA = Path(__file__).resolve().parents[1] / "mysql" / "schema6.sqlite.sql"


class RuntimeProbeTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.path = self.root / "synthetic.sqlite3"
        with sqlite3.connect(self.path) as db:
            db.executescript(SCHEMA.read_text(encoding="utf-8"))
            db.execute("PRAGMA user_version=6")
            key = b"stageqa_0123abcd".hex()
            db.execute(
                "INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,cash,bank,last_login,created_at,updated_at) "
                "VALUES(1,?,?,?,'',0,1100,500,123,100,124)", (key, key, "NEVER-READ-this-auth-fixture")
            )
            db.execute("INSERT INTO families VALUES(2,'fixture','74657374',1,100)")
            db.execute("INSERT INTO family_members VALUES(1,2,100)")

    def test_fixture_values_and_no_auth_blob(self):
        content = fixture(self.path, 1)
        self.assertIn("#define PROBE_CASH (1100)", content)
        self.assertIn("#define PROBE_FAMILY (2)", content)
        self.assertNotIn("NEVER-READ", content)

    def test_rejects_nonsynthetic_login(self):
        with sqlite3.connect(self.path) as db:
            db.execute("UPDATE accounts SET login_key=?", (b"ordinary_player".hex(),))
        with self.assertRaisesRegex(ProbeError, "Only the synthetic"):
            fixture(self.path, 1)

    def test_rejects_snapshot_with_sidecar(self):
        Path(str(self.path) + "-wal").touch()
        with self.assertRaisesRegex(ProbeError, "standalone synthetic"):
            fixture(self.path, 1)

    def test_digest_and_architecture_checked(self):
        artifact = self.root / "artifact"
        artifact.write_bytes(b"known fixture")
        digest = hashlib.sha256(b"known fixture").hexdigest()
        self.assertEqual(verify_artifact(artifact, digest), b"known fixture")
        with self.assertRaisesRegex(ProbeError, "does not match"):
            verify_artifact(artifact, "0" * 64)
        with self.assertRaisesRegex(ProbeError, "ELF32"):
            verify_artifact(artifact, digest, elf=True)

    def test_report_requires_all_checks_and_emits_only_known_values(self):
        log = "\n".join("RELIVE_MYSQL_CHECK PASS " + label for label in EXPECTED_CHECKS)
        marker = f"\nRELIVE_MYSQL_RESULT checks={len(EXPECTED_CHECKS)} failures=0"
        self.assertIsNone(report_from_log(log))
        result = report_from_log("RAW-PRIVATE-DETAIL\n" + log + marker)
        self.assertEqual(result["status"], "PASS")
        self.assertNotIn("RAW-PRIVATE-DETAIL", str(result))
        self.assertFalse(result["login_tested"])
        self.assertFalse(result["production_writes"])
        self.assertEqual(report_from_log(log.split("\n", 1)[1] + marker)["status"], "FAIL")


if __name__ == "__main__":
    unittest.main()
