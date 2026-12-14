"""Index every available named texture, including declared affiliates.

The old world-only selection omitted names that the real DFF parser resolves.
"""
from pathlib import Path
import argparse, hashlib, json, re, struct, sys

def descriptor(path,name,probe):
    raw=path.read_bytes()
    if name!="gui":
        sys.path.insert(0,str(probe))
        from texture_container import readable_descriptor
        return readable_descriptor(raw,name)
    if hashlib.sha256(raw).hexdigest()!="6df3be8a2b2991ceb05c3ec771f9a2bc15457a605f560df283f6c7a2fb9fb11e":
        raise ValueError("Unrecognized GUI descriptor")
    from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes
    size=len(raw)//32*32
    decoder=Cipher(algorithms.AES(bytes.fromhex("a81a94fd239f15199afa05af82ab0292")),
        modes.CBC(bytes.fromhex("102f0a04afdf105f389da0bfdc0f00aa"))).decryptor()
    result=decoder.update(raw[:size])+decoder.finalize()+raw[size:]
    if hashlib.sha256(result).hexdigest()!="c2f5942c81d57ff3b6033d1a899ab70e132e210454715e4b04fea8504643b801":
        raise ValueError("GUI descriptor verification")
    return result

def build(cache,probe):
    choices={};errors=[]
    for folder in sorted((cache/"texdb").iterdir()):
        if not folder.is_dir():continue
        name=folder.name;text=folder/(name+".txt")
        if not text.exists():continue
        variant="dxt" if (folder/(name+".dxt.dat")).exists() else "pvr"
        try:
            lines=descriptor(text,name,probe).decode("utf-8").splitlines()
            rows=[line for line in lines if line.startswith('"')]
            toc=(folder/(name+"."+variant+".toc")).read_bytes()
            if len(toc)!=4*(len(rows)+1):raise ValueError("Texture descriptor/index count mismatch")
            data=folder/(name+"."+variant+".dat")
            if struct.unpack_from("<I",toc)[0]!=data.stat().st_size:raise ValueError("Texture bank size mismatch")
            mapping={}
            with data.open("rb") as f:
                for index,line in enumerate(rows):
                    texture=re.match(r'"([^"]+)"',line)[1]
                    attrs=dict(re.findall(r"(\w+)=([^\s\"]+)",line));off=struct.unpack_from("<I",toc,4*(index+1))[0]
                    record=None
                    if off!=0xffffffff:
                        f.seek(off);header=f.read(16)
                        if len(header)!=16:raise ValueError("Truncated texture header")
                        _,codec,w,h,size,_=struct.unpack("<HHHHII",header)
                        if size<4 or off+12+size>data.stat().st_size:raise ValueError("Texture bank range")
                        record={"source":data.relative_to(cache).as_posix().lower(),"offset":off,
                            "bytes":12+size,"header":header.hex(),"codec":codec,"pixels":w*(h&0x7fff)}
                    mapping[texture]=(attrs,record)
            def resolve(texture,visited=None):
                visited=set() if visited is None else visited
                if texture in visited:raise ValueError("Affiliate cycle")
                visited.add(texture);attrs,record=mapping[texture]
                if record:return record
                return resolve(attrs["affiliate"],visited)
            for texture in mapping:
                try:
                    record=dict(resolve(texture),name=texture.lower())
                    choices.setdefault(texture.lower(),[]).append(record)
                except (ValueError,KeyError) as error:errors.append({"bank":name,"name":texture,"error":str(error)})
        except (ValueError,OSError,UnicodeError) as error:errors.append({"bank":name,"error":str(error)})
    return choices,errors

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--cache",type=Path,required=True)
    p.add_argument("--probe",type=Path,required=True);p.add_argument("--base",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True);p.add_argument("--python-libs",type=Path)
    a=p.parse_args()
    if a.python_libs:sys.path.insert(0,str(a.python_libs))
    choices,errors=build(a.cache,a.probe);base=json.loads(a.base.read_text())
    rows={row["name"]:row for row in base["dictionaries"]["game"]}
    for name,variants in choices.items():
        if name not in rows:
            supported=[r for r in variants if r["codec"] in [0x83f0,0x83f1,0x83f2,0x83f3,0x1401,0x8363,0x8033,0x8034]]
            if supported:rows[name]=max(supported,key=lambda r:r["pixels"])
    result={"dictionaries":{"game":[rows[n] for n in sorted(rows)]},"indexErrors":errors}
    a.out.write_text(json.dumps(result,separators=(",",":")),encoding="utf-8")
    print(json.dumps({"original":len(base["dictionaries"]["game"]),"indexedNames":len(choices),"selected":len(rows),"errors":errors[:15]},indent=2))
