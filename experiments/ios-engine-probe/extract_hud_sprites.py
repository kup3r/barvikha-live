"""Recover original texture bytes as DDS/PNG; no redraw or invented assets."""
from pathlib import Path
import struct,re,io,json,hashlib
from PIL import Image
import argparse
parser=argparse.ArgumentParser()
parser.add_argument('--cache',type=Path,required=True)
parser.add_argument('--destination',type=Path,required=True)
args=parser.parse_args()
root=(args.cache/'texdb/mobile').resolve();destination=args.destination.resolve()
assert root.is_dir() and not destination.exists(), 'Use a new destination directory'
assert destination!=root and root not in destination.parents and destination not in root.parents, 'Source and destination must not overlap'
destination.mkdir(parents=True)
names=[re.match(r'^"([^"]+)"',s)[1]for s in (root/'mobile.txt').read_text().splitlines()if s.startswith('"')]
toc=(root/'mobile.dxt.toc').read_bytes();results=[]
targets=['armoricon','horn','brake','handbrake','accelerate','hud_left','hud_right','hud_trailer','hud_analognub','hud_circle']
with(root/'mobile.dxt.dat').open('rb')as f:
    for name in targets:
        index=names.index(name);offset=struct.unpack_from('<I',toc,(index+1)*4)[0]
        assert offset!=0xffffffff
        f.seek(offset);header=f.read(16);_,codec,width,height,length,_=struct.unpack('<HHHHII',header);height&=0x7fff
        assert codec in[0x83f0,0x83f1,0x83f2,0x83f3]
        fourcc=b'DXT1' if codec in[0x83f0,0x83f1]else b'DXT3'if codec==0x83f2 else b'DXT5'
        count=((width+3)//4)*((height+3)//4)*(8 if fourcc==b'DXT1' else 16)
        assert count<=length-4
        payload=f.read(count);assert len(payload)==count
        fields=[124,0x81007,height,width,count,0,0]+[0]*11+[32,4,struct.unpack('<I',fourcc)[0],0,0,0,0,0]+[0x1000,0,0,0,0]
        assert len(fields)==31
        dds=b'DDS '+struct.pack('<31I',*fields)+payload
        (destination/(name+'.dds')).write_bytes(dds)
        decoded=Image.open(io.BytesIO(dds));decoded.load();decoded.convert('RGBA').save(destination/(name+'.png'))
        results.append({'name':name,'width':width,'height':height,'source':'texdb/mobile/mobile.dxt.dat','offset':offset,'codec':hex(codec),'compressedLevelSHA256':hashlib.sha256(payload).hexdigest(),'png':name+'.png'})
(destination/'index.json').write_text(json.dumps({'sourceDataSHA256':hashlib.sha256((root/'mobile.dxt.dat').read_bytes()).hexdigest(),'sprites':results,'inGameHUDConnected':False},indent=2))
print('Recovered',len(results),'original sprites, DDS and PNG; game integration pending')
