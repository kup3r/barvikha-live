"""Offline packaging safety tests; dependencies and evidence are synthetic."""
from contextlib import redirect_stdout
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import make_package as pack


def sha(data):
    return hashlib.sha256(data).hexdigest()


class ReviewPackageTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='relive-package-test-')
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.project = self.root / 'repo'
        self.source = self.project / 'server'
        self.reports = self.project / 'research'
        self.runtime = self.root / 'runtime' / 'Server'
        self.amx = self.runtime / 'gamemodes/barviha.amx'
        self.final = self.root / 'out/review.zip'
        self.raw = 'new title[] = "Проверка";\nmain() {}\n'.encode()
        self.raw += (
            b'if(version>13){print("[Barviha] Unsupported database schema");return false;}\n'
            b'return BV_SQL("PRAGMA user_version=13");\n'
        )
        self.compiled_source = self.raw.decode().encode('cp1251').replace(b'\n', b'\r\n')
        self.binary = b'\x00\x00\x00\x00' + struct.pack('<H', 0xF1E0) + b'synthetic-mode'
        self.write(self.amx, self.binary)
        self.write(self.runtime / 'filterscripts/bv_console.amx', self.binary + b'bridge')
        self.write(self.runtime / 'gamemodes/barviha.pwn', self.compiled_source)
        self.write(self.runtime / 'scriptfiles/barviha_accounts.sqlite3', b'fixture DB must not ship')
        self.write(self.runtime / 'config.json', b'fixture live config must not ship')
        self.write(self.runtime / pack.OWNER_KEY, b'fixture owner key must not ship by default')
        for name in pack.SOURCE_FILES:
            self.write(self.source / name, self.raw if name == 'gamemodes/barviha.pwn' else b'source fixture')
        for name in ('COVERAGE.md', 'DECISIONS.md'):
            self.write(self.project / name, b'docs fixture')
        for name in pack.REVIEW_REPORTS:
            self.write(self.reports / name, b'{}')
        self.proof = {
            'status': 'PASS', 'commit': 'b' * 40, 'binaryIdenticalAcrossPlatforms': True,
            'runURL': 'https://github.com/kup3r/barvikha-live/actions/runs/1234',
            'results': [
                {'platform': 'Linux', 'amxSHA256': sha(self.binary), 'rawSourceSHA256': sha(self.raw),
                 'stage5Checks': 505, 'private_note': 'must-not-be-shipped'},
                {'platform': 'Windows', 'amxSHA256': sha(self.binary),
                 'rawSourceSHA256': sha(self.raw.replace(b'\n', b'\r\n'))},
            ],
            'private_note': 'must-not-be-shipped',
        }
        self.pinned = self.reports / pack.CI_PROOF
        self.write_proof(self.pinned)
        self.addCleanup(patch.stopall)
        patch.object(pack, '_source_directory', return_value=self.source).start()
        self.install = patch.object(pack, 'install', side_effect=self.install_fixture).start()

    @staticmethod
    def write(path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def install_fixture(self, root, _cache, _platform):
        elf = b'\x7fELF\x01\x01' + b'\x00' * 12 + struct.pack('<H', 3)
        for name in pack.DEPENDENCIES:
            self.write(root / name, elf if name.endswith('.so') else b'dep fixture')

    def write_proof(self, path):
        self.write(path, json.dumps(self.proof).encode())

    def package(self, **kwargs):
        with redirect_stdout(io.StringIO()):
            return pack.package(self.amx, self.final, **kwargs)

    def assert_no_drafts(self):
        self.assertEqual(list(self.final.parent.glob('.barviha-package-*')), [])

    def assert_closed(self, pattern):
        with self.assertRaisesRegex(ValueError, pattern):
            self.package()
        self.assertFalse(self.final.parent.exists())
        self.install.assert_not_called()

    def test_manifest_schema_uses_mode_declaration(self):
        self.package()
        with zipfile.ZipFile(self.final) as z:
            self.assertEqual(json.loads(z.read('build.json'))['schemaVersion'], 13)

    def test_unknown_or_inconsistent_schema_not_packaged(self):
        for changed in [
            self.raw.replace(b'PRAGMA user_version=13', b'PRAGMA user_version=12'),
            self.raw + b'BV_SQL("PRAGMA user_version=13");',
        ]:
            with self.subTest(changed=changed):
                self.write(self.source / 'gamemodes/barviha.pwn', changed)
                self.write(self.runtime / 'gamemodes/barviha.pwn', changed.decode().encode('cp1251'))
                self.assert_closed('consistent declared SQLite schema version')

    def test_amx_mismatch_has_no_output_or_dependency_download(self):
        self.proof['results'][1]['amxSHA256'] = 'a' * 64
        self.write_proof(self.pinned)
        self.assert_closed('Compiled AMX does not match')

    def test_unrelated_source_hash_cannot_hide_behind_a_matching_row(self):
        self.proof['results'][1]['rawSourceSHA256'] = sha(b'unrelated')
        self.write_proof(self.pinned)
        self.assert_closed('Pawn source does not match')

    def test_runtime_cp1251_copy_must_match_source(self):
        self.write(self.runtime / 'gamemodes/barviha.pwn', b'main() {return 1;}')
        self.assert_closed('Compiled runtime copy does not match')

    def test_missing_ci_evidence_does_not_make_unverified_zip(self):
        self.pinned.unlink()
        self.assert_closed('Missing CI evidence')

    def test_duplicate_or_empty_platform_proof_is_rejected(self):
        self.proof['results'][1]['platform'] = 'Linux'
        self.write_proof(self.pinned)
        self.assert_closed('two distinct platforms')
        self.proof['results'] = []
        self.write_proof(self.pinned)
        self.assert_closed('one Windows and one Linux')

    def test_line_endings_variant_cannot_replace_exact_raw_source_match(self):
        self.proof['results'][0]['rawSourceSHA256'] = self.proof['results'][1]['rawSourceSHA256']
        self.write_proof(self.pinned)
        self.assert_closed('exact raw source SHA-256 match')

    def test_new_matching_proof_replaces_stale_default_in_archive_not_checkout(self):
        matching = self.root / 'different-proof-name.json'
        self.write_proof(matching)
        self.proof['results'][0]['amxSHA256'] = 'a' * 64
        self.write_proof(self.pinned)
        stale = self.pinned.read_bytes()
        digest = self.package(ci_evidence=matching)
        self.assertEqual(self.pinned.read_bytes(), stale)
        self.assertEqual(digest, sha(self.final.read_bytes()))
        self.assert_no_drafts()
        with zipfile.ZipFile(self.final) as z:
            self.assertIsNone(z.testzip())
            self.assertIn('gamemodes/barviha.amx', z.namelist())
            self.assertEqual(z.read('gamemodes/barviha.amx'), self.binary)
            self.assertEqual(z.read('gamemodes/barviha.pwn'), self.raw)
            self.assertNotIn('config.json', z.namelist())
            self.assertNotIn('scriptfiles/barviha_accounts.sqlite3', z.namelist())
            self.assertNotIn(pack.OWNER_KEY, z.namelist())
            self.assertFalse(json.loads(z.read('build.json'))['ownerBootstrapKeyIncluded'])
            evidence = z.read(f'validation/{pack.CI_PROOF}')
            self.assertNotIn(b'must-not-be-shipped', evidence)
            self.assertEqual(json.loads(evidence)['runURL'], self.proof['runURL'])
        if os.name == 'posix':
            self.assertEqual(self.final.stat().st_mode & 0o077, 0)

    def test_default_matching_proof_packages_without_private_data(self):
        self.package()
        self.assertTrue(self.final.is_file())
        self.assert_no_drafts()

    def test_existing_artifact_is_not_read_or_replaced(self):
        self.write(self.final, b'keep existing artifact')
        self.pinned.unlink()
        with self.assertRaisesRegex(FileExistsError, 'Refusing to replace'):
            self.package()
        self.assertEqual(self.final.read_bytes(), b'keep existing artifact')
        self.install.assert_not_called()
        self.assert_no_drafts()

    def test_dangling_destination_symlink_remains_untouched(self):
        self.final.parent.mkdir()
        try:
            self.final.symlink_to(self.root / 'nonexistent.zip')
        except (NotImplementedError, OSError):
            self.skipTest('Symlink creation is unavailable')
        with self.assertRaisesRegex(FileExistsError, 'Refusing to replace'):
            self.package()
        self.assertTrue(self.final.is_symlink())
        self.assertFalse((self.root / 'nonexistent.zip').exists())
        self.install.assert_not_called()
        self.assert_no_drafts()

    def test_destination_race_cannot_overwrite_other_artifact(self):
        link = os.link

        def race(draft, destination):
            destination.write_bytes(b'other publisher won')
            link(draft, destination)

        with patch.object(pack.os, 'link', side_effect=race):
            with self.assertRaisesRegex(FileExistsError, 'Refusing to replace'):
                self.package()
        self.assertEqual(self.final.read_bytes(), b'other publisher won')
        self.assert_no_drafts()

    def test_midstream_error_discards_draft(self):
        (self.source / 'FAMILIES.md').unlink()
        with self.assertRaises(FileNotFoundError):
            self.package()
        self.assertFalse(self.final.exists())
        self.assert_no_drafts()

    def test_bad_crc_refuses_publication_even_with_matching_provenance(self):
        with patch.object(pack.zipfile.ZipFile, 'testzip', return_value='gamemodes/barviha.amx'):
            with self.assertRaisesRegex(ValueError, 'integrity verification failed'):
                self.package()
        self.assertFalse(self.final.exists())
        self.assert_no_drafts()

    def test_invalid_private_key_does_not_create_output(self):
        dummy_key = self.root / 'invalid-qa-key'
        self.write(dummy_key, b'not-a-private-bootstrap-code')
        with self.assertRaisesRegex(ValueError, 'Invalid owner bootstrap key'):
            self.package(owner_key=dummy_key)
        self.assertFalse(self.final.parent.exists())
        self.install.assert_not_called()

    def test_explicit_private_option_only_includes_supplied_synthetic_key(self):
        dummy_key = self.root / 'valid-qa-key'
        fake = b'0123456789abcdef' * 3
        self.write(dummy_key, fake + b'\n')
        self.package(owner_key=dummy_key)
        with zipfile.ZipFile(self.final) as z:
            self.assertEqual(z.read(pack.OWNER_KEY), fake + b'\n')
            self.assertTrue(json.loads(z.read('build.json'))['ownerBootstrapKeyIncluded'])

    def test_unsupported_atomic_publication_fails_closed(self):
        with patch.object(pack.os, 'link', side_effect=OSError('unsupported')):
            with self.assertRaisesRegex(OSError, 'hard-link support'):
                self.package()
        self.assertFalse(self.final.exists())
        self.assert_no_drafts()


if __name__ == '__main__':
    unittest.main()
