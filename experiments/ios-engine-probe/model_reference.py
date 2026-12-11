"""Independent NumPy baseline for the old APK's fixed model-resource codecs.
Never modifies the canonical cache or any executable/session/proof.
"""
from pathlib import Path
import struct,json,hashlib,shutil,collections
import numpy as np
np.seterr(over='ignore')
import argparse
parser=argparse.ArgumentParser()
parser.add_argument('--source',type=Path,required=True)
parser.add_argument('--destination',type=Path,required=True)
args=parser.parse_args()
root=args.source.resolve();out=args.destination.resolve()
assert root.is_dir() and not out.exists(), 'Use a new destination directory'
assert out!=root and root not in out.parents and out not in root.parents, 'Source and destination must not overlap'
out.mkdir(parents=True)
keys={2886945520: [437858185, 4065044607, 3868540918, 2594741846], 2618460816: [445656969, 4164659503, 3845578532, 715345443], 2618526352: [437858185, 4065044607, 3868581718, 2594741846], 353536308: [4196494291, 1904456495, 354828067, 675418659], 353536368: [445656969, 4164659503, 3845578532, 715345443, 1711730998, 2083322766, 3803885367, 606745722]}
def decode128(data,key):
    words=np.frombuffer(data,dtype='<u4').reshape(-1,4).copy();k=np.array(key,dtype=np.uint32)
    a,b,c,d=[words[:,i]^k[i+4]for i in range(4)]
    def rol(value,amount):return (np.uint32(value)<<amount)|(np.uint32(value)>>(np.uint32(32)-amount))
    s=0x9e3779b9*32&0xffffffff
    for _ in range(32):
        idx=(s>>11)&3
        nc=b-((a+np.uint32(s))^(rol(k[idx|4],c&31)+(c<<4))^(rol(k[idx],c>>27)+(c>>5)))
        s=(s-0x9e3779b9)&0xffffffff;idx=s&3
        na=d-((c+np.uint32(s))^(rol(k[idx|4],a&31)+(a<<4))^(rol(k[idx],a>>27)+(a>>5)))
        a,b,c,d=na,a,nc,c
    for i,v in enumerate([a,b,c,d]):words[:,i]=v-k[i]
    return words.tobytes()
def decrypt(data,key,xtea):
    words=np.frombuffer(data,dtype='<u4').reshape(-1,2).copy();a=words[:,0].copy();b=words[:,1].copy();k=np.array(key,dtype=np.uint32)
    delta=0x11fa8275 if xtea else 0x9e3779b9;rounds=16 if xtea else 8;s=delta*rounds&0xffffffff
    for _ in range(rounds):
        if xtea:
            b-=(((a<<4)^(a>>5))+a)^np.uint32((s+int(k[(s>>11)&3]))&0xffffffff)
            s=(s-delta)&0xffffffff
            a-=(((b<<4)^(b>>5))+b)^np.uint32((s+int(k[s&3]))&0xffffffff)
        else:
            b-=((a<<4)+k[2])^(a+np.uint32(s))^((a>>5)+k[3])
            a-=((b<<4)+k[0])^(b+np.uint32(s))^((b>>5)+k[1])
            s=(s-delta)&0xffffffff
    words[:,0]=a;words[:,1]=b
    return words.tobytes()
reports=[]
for src in sorted(root.rglob('*.img')):
    dst=out/src.relative_to(root);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
    counts=collections.Counter();examples=[];decodedKinds=collections.Counter();unusual=[]
    with dst.open('r+b')as f:
        magic,n=struct.unpack('<4sI',f.read(8));assert magic==b'VER2',(src,magic)
        directory=f.read(n*32);assert len(directory)==n*32
        for i in range(n):
            offset,sectors,arch=struct.unpack_from('<IHH',directory,i*32);size=(arch or sectors)*2048
            name=directory[i*32+8:i*32+32].split(b'\0',1)[0].decode('ascii',errors='replace')
            f.seek(offset*2048);header=f.read(16)
            if len(header)<4:assert size==0;continue
            magic=struct.unpack_from('<I',header)[0]
            if magic not in keys:continue
            f.seek(offset*2048);data=f.read(size);assert len(data)==size
            xtea=magic==0x15128934;start=12 if xtea else 16
            if xtea:blocks,length=struct.unpack_from('<II',header,4)
            else:length,blocks=struct.unpack_from('<II',header,4)
            assert 0<length<=size-start and blocks*2048<=length and size<64*1024*1024,(name,size,length,blocks)
            payload=bytearray(data[start:start+length]);encbytes=blocks*2048
            payload[:encbytes]=decode128(payload[:encbytes],keys[magic]) if magic==0x15128970 else decrypt(payload[:encbytes],keys[magic],xtea)
            chunk,length0,version=struct.unpack_from('<III',payload)
            rw=1<=chunk<=0x40 and version==0x1803ffff
            decodedKinds[f'{chunk:08x}']+=1
            if not rw and payload[:4]not in[b'COLL',b'COL2',b'COL3',b'COL4',b'ANPK',b'ANP3'] and len(unusual)<12:unusual.append({'name':name,'prefix':payload[:16].hex()})
            if rw:assert length0+12<=len(payload),(name,length0,len(payload))
            f.seek(offset*2048);f.write(payload);f.write(bytes(size-len(payload)))
            counts[f'{magic:08x}']+=1
            if len(examples)<5:examples.append({'file':name,'decodedSHA256':hashlib.sha256(payload).hexdigest(),'bytes':len(payload)})
    digest=hashlib.sha256()
    with dst.open('rb')as f:
        while block:=f.read(1024*1024):digest.update(block)
    report={'path':src.relative_to(root).as_posix(),'bytes':dst.stat().st_size,'converted':dict(counts),'decodedKinds':dict(decodedKinds),'unusualExamples':unusual,'sha256':digest.hexdigest(),'examples':examples}
    reports.append(report);print(report['path'],sum(counts.values()),report['sha256'],flush=True)
(out/'report.json').write_text(json.dumps({'archives':reports,'gameplayConfirmed':False},indent=2))
