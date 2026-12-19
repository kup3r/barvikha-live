"""Synthetic world diagnostic through the same argparse entry point."""
import contextlib
import hashlib
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch

import diagnose_world_cell as target


class WorldDiagnosticTests(unittest.TestCase):
    def run_cli(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(target.main(argv), 0)
        return json.loads(out.getvalue())

    def test_grid(self):
        active = self.run_cli('7', '20', '--mode', 'exterior')
        self.assertEqual(active['cell'], 'c136')
        self.assertEqual(active['nearbyCells'], ['c119', 'c120', 'c135', 'c136'])
        self.assertEqual(self.run_cli('3000', '-3000', '--mode', 'exterior')['cell'], 'c15')

    def test_synthetic_files_and_placement_origins(self):
        source = Path('/fixture/source')
        old = Path('/fixture/old')
        new = Path('/fixture/new')
        metadata = {
            source / 'data/default.dat': 'IDE data/test.ide\nIPL data/test.ipl\n',
            source / 'samp/gta.dat': '',
            source / 'data/test.ide': 'objs\n21, alpha, txd_one, 50, 0\n22, beta, txd_two, 50, 0\nend\n',
            source / 'data/test.ipl': 'inst\n21, alpha, 0, 10, 21, 8, 0, 0, 0, 1, -1\n'
                '22, beta, 1, 10, 21, 8, 0, 0, 0, 1, -1\n21, alpha, 13, 11, 20, 7, 0, 0, 0, 1, -1\nend\n',
        }
        files = {
            old / 'c136.bin': b'older mesh', new / 'c136.bin': b'newer mesh',
            old / 'c136.png': b'older atlas', new / 'c136.png': b'newer atlas',
            old / 'c136.col.bin': b'same', new / 'c136.col.bin': b'same',
            old / 'i136.bin': b'interior',
        }
        opts = ('--before-world', str(old), '--after-world', str(new), '--source-cache', str(source))
        with patch.object(Path, 'rglob', lambda path, pattern: list(metadata)), \
             patch.object(Path, 'is_file', lambda path: path in metadata or path in files), \
             patch.object(Path, 'read_text', lambda path, **kwargs: metadata[path]), \
             patch.object(Path, 'is_dir', lambda path: path in (old, new)), \
             patch.object(Path, 'is_symlink', lambda path: False), \
             patch.object(Path, 'exists', lambda path: path in files), \
             patch.object(Path, 'open', lambda path, *args: io.BytesIO(files[path])):
            exterior = self.run_cli('7', '20', '--mode', 'exterior', *opts)
            interior = self.run_cli('7', '20', '--mode', 'interior', *opts)
        rows = exterior['source']['candidates']
        self.assertEqual([r['sourceArea'] for r in rows], [0, 13])
        self.assertEqual([r['txd'] for r in rows], ['txd_one', 'txd_one'])
        self.assertEqual(rows[0]['ipl'], 'data/test.ipl:2')
        self.assertNotIn('/fixture/', json.dumps((exterior, interior)))
        self.assertTrue(exterior['comparison']['mesh']['changed'])
        self.assertTrue(exterior['comparison']['atlas']['changed'])
        self.assertFalse(exterior['comparison']['collision']['changed'])
        self.assertEqual(exterior['comparison']['mesh']['afterSHA256'], hashlib.sha256(b'newer mesh').hexdigest())
        self.assertEqual(interior['cell'], 'i136')
        self.assertIsNone(interior['comparison']['mesh']['changed'])
        self.assertEqual([r['modelID'] for r in interior['source']['candidates']], [22])

    def test_path_redaction(self):
        for name in ('/private/a.ide', 'C:/private/a.ide', '//machine/share/a.ide', '../a.ide'):
            self.assertIsNone(target.source_location({'source': name, 'line': 1}))
        error = io.StringIO()
        with patch.object(target, 'world', side_effect=OSError('/private/original/path')), contextlib.redirect_stderr(error):
            self.assertEqual(target.main(['1', '1', '--mode', 'interior', '--source-cache', '/private']), 1)
        self.assertNotIn('/private', error.getvalue())

    def test_invalid_inputs(self):
        for args in [('nan', '1'), ('1', '1', '--before-world', 'abc'), ('1', '1', '--radius', '101')]:
            with self.subTest(args=args), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as error:
                target.main([*args, '--mode', 'exterior'])
            self.assertEqual(error.exception.code, 2)


if __name__ == '__main__':
    unittest.main()
