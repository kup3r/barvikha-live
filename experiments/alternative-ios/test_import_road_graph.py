"""Run directly with python3; constructs fake geometry only."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import import_road_graph as imp


def synthetic(*, lane=1<<8, flags=(0,1<<12), target=(1,0), att=1,
              xyz=(0,0,0,240,0,320), offsets=(0,1,2)):
    data = bytearray(struct.pack('<8I', 0x44524453,1,2,len(target),1,0,0,0))
    for fmt, values in [('h',xyz),('I',offsets),('I',flags),('B',(0,0)),('I',target),
                        ('I',(0,)*len(target)),('h',(120,0)),('I',(att,)),('b',(100,0)),('I',(lane,))]:
        data.extend(struct.pack(f'<{len(values)}{fmt}', *values))
        data.extend(bytes((-len(data))%4))
    return bytes(data)


def receipt(data):
    return {'version':1,'mapID':'a'*64,'sdrdSHA256':hashlib.sha256(data).hexdigest(),
            'coordinates':'gta-world-xy','verifiedOnTargetMap':True,'verificationNote':'synthetic only',
            'speedClassKmh':[36,72,55,80]}


def convert(**kw):
    src = synthetic(**kw)
    with patch.object(imp,"survey"):  # topology unit tests contain two nodes; survey has its own integration tests
        return imp.make_graph(src,receipt(src),'a'*64)


class ImportTests(unittest.TestCase):
    def test_direction_weight_and_scale(self):
        g = convert()
        self.assertEqual(g['edges'],[{'from':0,'to':1,'seconds':5.0}])  # XYZ length = 50 m
        self.assertEqual(g['nodes'],[{'id':0,'x':0,'y':0},{'id':1,'x':30,'y':0}])
        self.assertEqual(convert(lane=1<<11)['edges'],[{'from':1,'to':0,'seconds':2.5}])
        self.assertEqual(len(convert(lane=(1<<8)|(1<<11))['edges']),2)
        self.assertEqual(convert(att=0)['edges'],[{'from':1,'to':0,'seconds':2.5}])

    def test_duplicate_arcs_collapsed_and_disallowed_arcs_skipped(self):
        self.assertEqual(len(convert(target=(1,1,0),offsets=(0,2,3))['edges']),1)
        for flags in (32,64,128,256,1024):
            with self.subTest(flags=flags), self.assertRaises(imp.InvalidRoadData):
                convert(flags=(0,flags))
        for kw in ({'lane':0},{'xyz':(0,0,0,0,0,40)}):
            with self.assertRaises(imp.InvalidRoadData): convert(**kw)

    def test_malformed_structure(self):
        good = synthetic()
        for data in [good[:-1], good+b'\0', good[:22], synthetic(target=(2,0)), synthetic(att=2),
                     synthetic(offsets=(0,3,2)), synthetic(offsets=(1,1,2)),
                     bytes(16)+good[16:]]:
            with self.assertRaises(imp.InvalidRoadData): imp.make_graph(data,receipt(data),'a'*64)

    def test_map_provenance_and_unknown_profile_refused(self):
        data=synthetic()
        for key,value in [('verifiedOnTargetMap',False),('coordinates','unknown'),('sdrdSHA256','0'*64),
                          ('verificationNote',' '),('version',True),('mapID','different-cache-id'),
                          ('speedClassKmh',[1,2,3]),('speedClassKmh',[True,2,3,4]),
                          ('speedClassKmh',[1e300,2,3,4]),('speedClassKmh',[1,0,3,4])]:
            with self.subTest(key=key,value=value), self.assertRaises(imp.InvalidRoadData):
                imp.make_graph(data,{**receipt(data),key:value},'a'*64)

    def test_transactional_cli(self):
        with tempfile.TemporaryDirectory() as folder:
            folder=Path(folder)
            source,binding,out=[folder/p for p in ('roads.bin','binding.json','road.json')]
            # Real end-to-end three-point synthetic survey, 100m x 100m coverage.
            raw=bytearray(struct.pack('<8I',0x44524453,1,3,2,2,0,0,0))
            for fmt,values in [('h',(0,0,0,800,0,0,800,800,0)),('I',(0,1,2,2)),('I',(0,0,0)),
                               ('B',(0,0,0)),('I',(1,2)),('I',(0,1)),('h',(0,0,0,0)),('I',(1,2)),
                               ('b',(100,0,0,100)),('I',(1<<8,1<<8))]:
                raw.extend(struct.pack(f'<{len(values)}{fmt}',*values))
                raw.extend(bytes((-len(raw))%4))
            data=bytes(raw)
            b=receipt(data)
            b['surveyedRoadNodes']=[dict(label=name,x=x,y=y,z=0) for name,x,y in [('A',0,0),('B',100,0),('C',100,100)]]
            source.write_bytes(data); binding.write_text(json.dumps(b))
            args=[sys.executable,str(Path(imp.__file__)), '--roads',str(source),'--binding',str(binding),
                  '--map-id','a'*64,'--out',str(out)]
            result=subprocess.run(args,capture_output=True,check=True)
            original=out.read_bytes()
            self.assertEqual(json.loads(result.stdout)['graphSHA256'],hashlib.sha256(original).hexdigest())
            self.assertEqual(json.loads(original)['edges'][0]['seconds'],10.0)
            binding.write_text('{"version":1,"version":1}')
            self.assertNotEqual(subprocess.run(args,capture_output=True).returncode,0)
            self.assertEqual(out.read_bytes(),original)
            with self.assertRaises(imp.InvalidRoadData): imp.convert(source,binding,'a'*64,source)

if __name__=='__main__': unittest.main()
