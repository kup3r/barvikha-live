import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
import zlib

from texture_container import UnsupportedTextureDatabase, readable_descriptor, wrap


class TextureContainerTests(unittest.TestCase):
    def fixture(self, root):
        folder = root / 'texdb' / 'example'
        folder.mkdir(parents=True)
        text = b'cat=0 name=Default\n"road" width=4 height=4\n"road_copy" "affiliate=road"\n'
        data = struct.pack('<HHHHII', 0x1234, 0x83f0, 4, 4, 12, 0) + bytes(range(8))
        toc = struct.pack('<III', len(data), 0, 0xffffffff)
        thumbs = b'original-thumbnail-bytes'
        for name, value in [('txt', text), ('dxt.dat', data), ('dxt.toc', toc), ('dxt.tmb', thumbs)]:
            (folder / ('example.' + name)).write_bytes(value)
        return folder, text, toc, data, thumbs

    def test_round_trip_keeps_payload_and_affiliate_and_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder, text, toc, data, thumbs = self.fixture(root)
            before = {p.name: p.read_bytes() for p in folder.iterdir()}
            destination = root / 'converted' / 'game.bin'
            record = wrap(root, destination, 'example', 'dxt')
            actual = destination.read_bytes()
            header = struct.unpack('<4s15I', actual[:64])
            self.assertEqual(header[:6], (b'RSC1', 1, 64, len(actual), 2, 2))
            self.assertEqual(actual[64:], text + toc + data + thumbs)
            self.assertEqual(header[8], zlib.crc32(text))
            self.assertEqual(header[11], zlib.crc32(toc))
            self.assertEqual(record['sha256'], hashlib.sha256(actual).hexdigest())
            self.assertEqual(before, {p.name: p.read_bytes() for p in folder.iterdir()})

    def test_bad_offsets_do_not_leave_a_playable_looking_container(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder, _, _, data, _ = self.fixture(root)
            (folder / 'example.dxt.toc').write_bytes(struct.pack('<III', len(data), len(data) + 10, 0xffffffff))
            destination = root / 'game.bin'
            with self.assertRaises(UnsupportedTextureDatabase):
                wrap(root, destination, 'example', 'dxt')
            self.assertFalse(destination.exists())

    def test_unknown_encoded_descriptor_is_rejected(self):
        with self.assertRaises(UnsupportedTextureDatabase):
            readable_descriptor(bytes(range(256)), 'samp')


if __name__ == '__main__':
    unittest.main()
