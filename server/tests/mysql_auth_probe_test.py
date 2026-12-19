"""No network or password derivation; isolated auth launcher contract/guard checks."""
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mysql_runtime_probe import AUTH_CHECKS, ProbeError, auth_contract, auth_fixture, report_from_log
from stage1_test import export_synthetic_fixture


SERVER = Path(__file__).resolve().parents[1]


class AuthProbeTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / "fixture.sqlite3"
        with sqlite3.connect(self.source) as db:
            db.executescript((SERVER / "mysql" / "schema6.sqlite.sql").read_text(encoding="utf-8"))
            db.execute("PRAGMA user_version=6")
            raw = b"StageQA_0123abcd"
            db.execute(
                "INSERT INTO accounts(id,login_key,login_hex,password_hash,rus_hex,rus_enabled,created_at,updated_at) "
                "VALUES(1,?,?,?,'',0,11,12)", (raw.lower().hex(), raw.hex(), "$2b$12$" + "A" * 53)
            )

    def test_extraction_contains_only_pure_functions_and_bounds(self):
        source = (SERVER / "gamemodes" / "barviha.pwn").read_text(encoding="utf-8")
        text = auth_contract(source)
        self.assertIn("#define BV_PASSWORD_MIN (8)", text)
        self.assertIn("#define BV_PASSWORD_MAX (32)", text)
        self.assertIn("stock bool:BVAuth_Password", text)
        self.assertIn("stock bool:BVAuth_ValidHash", text)
        self.assertNotIn("BVAuth_Success", text)
        self.assertNotIn("BVDB_", text)
        with self.assertRaises(ProbeError):
            auth_contract(source.replace("stock bool:BVAuth_Password(", "stock bool:Other("))

    def test_fixture_input_is_cyrillic_and_not_compiled_into_macros(self):
        # This value is dummy test input, not a password matching even the synthetic hash.
        sample = "Учебный_тест9"
        macros, encoded, forbidden = auth_fixture(self.source, 1, sample)
        self.assertIn("StageQA_0123abcd", macros)
        self.assertNotIn(sample, macros)
        self.assertIn(encoded.hex().encode(), forbidden)
        self.assertIn(sample.encode("utf-8"), forbidden)
        self.assertIn(sample.encode("cp1251"), forbidden)
        with self.assertRaisesRegex(ProbeError, "Cyrillic"):
            auth_fixture(self.source, 1, "fixture-ascii-only")

    def test_wrong_scheme_and_missing_case_are_rejected(self):
        with sqlite3.connect(self.source) as db:
            db.execute("UPDATE accounts SET password_scheme='other' WHERE id=1")
        with self.assertRaisesRegex(ProbeError, "bcrypt fixture"):
            auth_fixture(self.source, 1, "Учебный_тест9")
        with self.assertRaisesRegex(ProbeError, "missing"):
            auth_fixture(self.source, 2, "Учебный_тест9")

    def test_auth_report_is_distinct_from_game_login(self):
        log = "\n".join("RELIVE_MYSQL_CHECK PASS " + label for label in AUTH_CHECKS)
        log += f"\nRELIVE_MYSQL_RESULT checks={len(AUTH_CHECKS)} failures=0"
        result = report_from_log(log, True)
        self.assertEqual(result["status"], "PASS")
        self.assertTrue(result["synthetic_password_verified"])
        self.assertFalse(result["login_tested"])
        self.assertFalse(result["production_writes"])
        self.assertEqual(report_from_log(log, False)["status"], "FAIL")

    def test_synthetic_export_is_create_only(self):
        dest = self.root / "export.sqlite3"
        export_synthetic_fixture(self.source, dest)
        with sqlite3.connect(dest) as db:
            self.assertEqual(db.execute("SELECT count(*) FROM accounts").fetchone(), (1,))
            self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (6,))
        original = dest.read_bytes()
        with self.assertRaises(FileExistsError):
            export_synthetic_fixture(self.source, dest)
        self.assertEqual(original, dest.read_bytes())


if __name__ == "__main__":
    unittest.main()
