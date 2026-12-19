#!/usr/bin/env python3
"""Synthetic tests only: these fixtures must never be used as the game's road network."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import author_road_graph as survey


class SurveyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.index, self.nodes, self.segments, self.out = [root / f for f in ("index.json", "n.csv", "e.csv", "g.json")]
        self.index.write_bytes(b'{"test-fixture":true}\r\n')
        self.digest = hashlib.sha256(self.index.read_bytes()).hexdigest()
        # The synthetic segments cross in XY, with two intentionally distinct
        # junction IDs at that location and asymmetric direction/weight.
        self.n = "id,x,y\n9,0,10\n2,-10,0\n5,0,0\n3,10,0\n8,0,0\n7,0,-10\n"
        self.e = "from,to,speed_kmh,seconds\n2,5,36,\n5,3,,3.25\n7,8,,4\n8,9,,5\n3,5,,2\n"
        self.write()

    def write(self):
        self.nodes.write_text(self.n, encoding="utf-8")
        self.segments.write_text(self.e, encoding="utf-8")

    def build(self):
        return survey.build(self.index, self.digest, self.nodes, self.segments, self.out)

    def reject(self, text):
        self.out.write_bytes(b"known-good")
        with self.assertRaisesRegex(ValueError, text):
            self.build()
        self.assertEqual(self.out.read_bytes(), b"known-good")

    def test_direction_crossing_and_weights(self):
        self.assertEqual(self.build(), (6, 5, self.digest))
        g = json.loads(self.out.read_bytes())
        self.assertEqual((g["version"], g["mapID"]), (1, self.digest))
        self.assertEqual([n["id"] for n in g["nodes"]], [2, 3, 5, 7, 8, 9])
        self.assertEqual({(e["from"],e["to"]):e["seconds"] for e in g["edges"]},
                         {(2,5):1.0,(5,3):3.25,(3,5):2,(7,8):4,(8,9):5})

    def test_exact_index_bytes(self):
        self.index.write_bytes(self.index.read_bytes().rstrip())
        self.reject("SHA-256")

    def test_invalid_node_or_weight(self):
        for bad in ("from,to,speed_kmh,seconds\n", self.e + "2,88,,3\n", self.e + "2,5,,7\n",
                    self.e + "2,9,,\n", self.e + "2,9,36,2\n", self.e + "2,9,,nan\n",
                    self.e + "2,9,,90000\n", self.e + "2,9,-4,\n", self.e + "5,8,,2\n",
                    self.e + "2,9,1e-308,\n", self.e + "3,3,,2\n", "From,to,speed_kmh,seconds\n"):
            with self.subTest(bad=bad[-20:]):
                self.segments.write_text(bad, encoding="utf-8")
                self.reject(".*")

    def test_float32_collision(self):
        self.n = "id,x,y\n1,99999,10\n2,99999.00001,10\n"
        self.e = "from,to,speed_kmh,seconds\n1,2,,4\n"
        self.write()
        self.reject("zero-length")

    def test_invalid_node(self):
        for row in ("5,4,9", "17,inf,10", "17,1,-100001", "2147483648,2,1", "01,2,1", "11,1,3,2"):
            with self.subTest(row=row):
                self.nodes.write_text(self.n + row + "\n", encoding="utf-8")
                self.reject(".*")

    def test_native_limits(self):
        for limit, cap in (("MAX_GRAPH", 1), ("MAX_NODES", 4), ("MAX_EDGES", 2), ("MAX_INDEX", 2), ("MAX_CSV", 4)):
            with self.subTest(limit=limit), patch.object(survey, limit, cap):
                self.reject(".*")

    def test_keep_previous_if_replace_fails(self):
        self.out.write_bytes(b"known-good")
        with patch("author_road_graph.os.replace", side_effect=OSError("test")), self.assertRaises(OSError):
            self.build()
        self.assertEqual(self.out.read_bytes(), b"known-good")
        self.assertFalse(list(self.out.parent.glob(".road-survey-*")))

    def test_writer_never_replaces_input(self):
        self.out = self.index
        with self.assertRaisesRegex(ValueError, "replace an input"):
            self.build()
        self.assertEqual(hashlib.sha256(self.index.read_bytes()).hexdigest(), self.digest)


if __name__ == "__main__":
    unittest.main()
