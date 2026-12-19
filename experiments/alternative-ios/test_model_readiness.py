"""Read actual checked-in receipts and exercise CLI and non-admission safeguards."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from model_readiness import ROOT, inspect, select


class ModelReadinessTests(unittest.TestCase):
    def test_priora_is_not_packaged_or_enabled(self):
        report = inspect("vehicle", "15058")
        self.assertEqual(report, inspect("vehicle", "priora"))
        self.assertTrue(report["source"]["sourceResolved"])
        self.assertTrue(report["source"]["nativeCPUConverted"])
        self.assertIsNone(report["packagedModelEvidence"])
        self.assertEqual(report["dealership"], [])
        self.assertFalse(report["runtimeVerified"])

    def test_shipped_expansion_model_and_runtime_id_agree(self):
        report = inspect("vehicle", "oka")
        self.assertEqual(report["source"]["id"], 15091)
        self.assertEqual(report["packagedModelEvidence"]["runtimeID"], 400)
        self.assertEqual(report["dealership"], [{"title": "Ока", "runtimeID": 400}])
        self.assertFalse(report["runtimeVerified"])

    def test_vehicle_runtime_mismatch_and_package_receipt_mismatch_fail_closed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "research").mkdir()
            (root / "server/gamemodes").mkdir(parents=True)
            for name in ("full-source-content-catalog.json", "stage4-model-expansion.json",
                         "stage4-model-expansion-validation.json"):
                shutil.copyfile(ROOT / "research" / name, root / "research" / name)
            pawn = (ROOT / "server/gamemodes/barviha.pwn").read_text(encoding="utf-8")
            self.assertIn("15091,400", pawn)
            (root / "server/gamemodes/barviha.pwn").write_text(
                pawn.replace("15091,400", "15091,499", 1), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "runtime ID disagrees"):
                inspect("vehicle", "oka", root=root)
            metadata = root / "research/stage4-model-expansion.json"
            doc = json.loads(metadata.read_text())
            doc["vehicleCount"] += 1
            metadata.write_text(json.dumps(doc))
            with self.assertRaisesRegex(ValueError, "package metadata disagree"):
                inspect("vehicle", "oka", root=root)

    def test_skins_distinguish_different_blockers_and_a_packaged_model(self):
        self.assertFalse(inspect("skin", "0")["source"]["sourceResolved"])
        self.assertIn("Source upright idle pose failed", inspect("skin", "221")["blockers"])
        self.assertEqual(inspect("skin", "1")["packagedModelEvidence"]["model"], "1andresilva")

    def test_accessory_has_no_guessed_identity_and_source_name_must_match_exactly(self):
        self.assertIsNone(inspect("accessory", "cap")["packagedModelEvidence"])
        with self.assertRaisesRegex(ValueError, "No exact authored"):
            inspect("vehicle", "prio")
        with self.assertRaisesRegex(ValueError, "Ambiguous model"):
            select([{"id": 1, "model": "same"}, {"id": 2, "model": "same"}], "same")
        with self.assertRaisesRegex(ValueError, "Unexpected model name"):
            select([{"id": 1, "model": "../bad"}], "1")

    def test_optional_stage_lists_actual_missing_files(self):
        with tempfile.TemporaryDirectory() as directory:
            report = inspect("vehicle", "priora", Path(directory))
        self.assertEqual(report["localStage"]["status"], "missing")
        self.assertIn("models/priora.rig.json", report["localStage"]["files"])
        self.assertIn("seating.json", report["localStage"]["files"])

    def test_cli_gate_uses_reported_evidence_not_cpu_conversion(self):
        script = Path(__file__).with_name("model_readiness.py")
        args = [sys.executable, str(script), "vehicle"]
        blocked = subprocess.run([*args, "15058", "--require-packaged"], capture_output=True)
        self.assertEqual(blocked.returncode, 3)
        self.assertFalse(json.loads(blocked.stdout)["runtimeVerified"])
        recorded = subprocess.run([*args, "15091", "--require-packaged"], capture_output=True)
        self.assertEqual(recorded.returncode, 0)
        self.assertFalse(json.loads(recorded.stdout)["runtimeVerified"])
        unknown = subprocess.run([*args, "invented-model"], capture_output=True)
        self.assertEqual(unknown.returncode, 2)


if __name__ == "__main__":
    unittest.main()
