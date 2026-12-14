"""Bounded Barvikha mobile DAT -> PNG / PC RenderWare TXD conversion.

RLE format reference: rod1onov98/MobileTexDBEditor, MIT, commit
329297b5c58e52a8388db635596694cfbdc108cb, src/TextureDb.cpp.
This Python implementation preserves actual source pixels and never substitutes
an image for an unknown encoding or a truncated record.
"""
from pathlib import Path
from PIL import Image
import argparse, collections, hashlib, json, struct

MAX_PIXELS=4096*4096
CODECS={0x83f0:(8,1),0x83f1:(8,1),0x83f2:(16,2),0x83f3:(16,3),
        0x1401:(4,None),0x8363:(2,None),0x8033:(2,None),0x8034:(2,None)}

def first_mip_size(codec,width,height):
    if codec not in CODECS or not 0<width<=4096 or not 0<height<=4096:
        raise ValueError("Unsupported texture format/dimensions")
    block,_=CODECS[codec]
    return ((width+3)//4)*((height+3)//4)*block if codec in range(0x83f0,0x83f4) else width*height*block

def rle_decode(stored,expected,block):
    if len(stored)<4 or not 0<expected<=MAX_PIXELS*4:raise ValueError("Invalid bounded RLE input")
    block=max(4,block);control=stored[0];out=bytearray();at=4
    while len(out)<expected:
        if at>=len(stored):raise ValueError("Truncated RLE data")
        count=1
        if stored[at]==control:
            if at+2>len(stored):raise ValueError("Truncated RLE control")
            count=stored[at+1];at+=2
        if at+block>len(stored):raise ValueError("Truncated RLE block")
        room=expected-len(out)
        out.extend((stored[at:at+block]*count)[:room]);at+=block
    return bytes(out)

def unpack_record(data):
    if len(data)<16:raise ValueError("Truncated texture header")
    _,codec,width,height_word,stored_size,rle=struct.unpack_from("<HHHHII",data)
    height=height_word&0x7fff;expected=first_mip_size(codec,width,height)
    if stored_size<4 or len(data)!=12+stored_size:raise ValueError("Texture record size mismatch")
    stored=data[12:]
    if rle:encoded=rle_decode(stored,expected,CODECS[codec][0])
    else:
        if len(stored)-4<expected:raise ValueError("Truncated raw texture mip")
        encoded=stored[4:4+expected]
    return codec,width,height,encoded

def image_from_record(data):
    codec,width,height,encoded=unpack_record(data)
    _,bcn=CODECS[codec]
    if bcn is not None:
        result=Image.frombytes("RGBA",(width,height),encoded,"bcn",bcn)
        # OpenGL RGB DXT1 has no alpha channel, even in its three-colour mode.
        if codec==0x83f0:result.putalpha(255)
        return result
    if codec==0x1401:return Image.frombytes("RGBA",(width,height),encoded)
    pixels=bytearray(width*height*4)
    for index,(word,) in enumerate(struct.iter_unpack("<H",encoded)):
        if codec==0x8363:rgba=((word>>11)*255//31,((word>>5)&63)*255//63,(word&31)*255//31,255)
        elif codec==0x8033:rgba=tuple(((word>>shift)&15)*17 for shift in (12,8,4,0))
        else:rgba=(((word>>11)&31)*255//31,((word>>6)&31)*255//31,((word>>1)&31)*255//31,(word&1)*255)
        pixels[index*4:index*4+4]=bytes(rgba)
    return Image.frombytes("RGBA",(width,height),bytes(pixels))

class MobileTextures:
    def __init__(self,cache,plan):
        self.cache=Path(cache)
        self.paths={p.relative_to(cache).as_posix().lower():p for p in Path(cache).rglob("*") if p.is_file()}
        self.dictionaries=plan["dictionaries"]
        self.handles={}
        self.thumbnails={}
    def record(self,row):
        source=row["source"].lower()
        if source not in self.paths:raise ValueError("Missing texture bank: "+source)
        path=self.paths[source]
        if source not in self.handles:self.handles[source]=path.open("rb")
        stream=self.handles[source];offset=row["offset"];size=row["bytes"]
        if offset<0 or not 16<=size<=64*1024*1024 or offset+size>path.stat().st_size:
            raise ValueError("Texture source range")
        stream.seek(offset);data=stream.read(size)
        if len(data)!=size or data[:16].hex()!=row["header"]:raise ValueError("Texture source/header changed")
        return data
    def thumbnail(self,row):
        source=row["source"].lower()
        if source not in self.thumbnails:
            toc=self.paths[source[:-4]+".toc"].read_bytes()
            offsets=[v[0] for v in struct.iter_unpack("<I",toc)][1:]
            offsets=[v for v in offsets if v!=0xffffffff]
            raw=self.paths[source[:-4]+".tmb"].read_bytes();at=0;records=[]
            while at<len(raw):
                if at+16>len(raw):raise ValueError("Truncated thumbnail header")
                size=struct.unpack_from("<I",raw,at+8)[0]
                if size<4 or at+12+size>len(raw):raise ValueError("Truncated thumbnail")
                records.append(raw[at:at+12+size]);at+=12+size
            if len(records)!=len(offsets):raise ValueError("Thumbnail/index count mismatch")
            self.thumbnails[source]=dict(zip(offsets,records))
        data=self.thumbnails[source][row["offset"]]
        if data[:2]!=bytes.fromhex(row["header"])[:2]:raise ValueError("Thumbnail/source name hash mismatch")
        unpack_record(data)
        return data
    def supported_record(self,row):
        data=self.record(row)
        try:unpack_record(data);return data,None
        except ValueError as error:
            # Keep an existing original thumbnail, rather than invent missing
            # pixels in a truncated source base mip. Record its lower resolution.
            return self.thumbnail(row),str(error)
    def close(self):
        for stream in self.handles.values():stream.close()
        self.handles.clear()

def chunk(kind,data):return struct.pack("<III",kind,len(data),0x1803ffff)+data

def pc_dictionary(bank,rows):
    if len(rows)>2048:raise ValueError("Dictionary exceeds the native texture-count bound")
    natives=[];seen=set()
    for row in rows:
        name=row["name"].lower();encoded_name=name.encode("ascii")
        if not 0<len(encoded_name)<32 or name in seen:raise ValueError("Invalid/duplicate PC texture name: "+name)
        seen.add(name)
        data,_=bank.supported_record(row);codec,width,height,payload=unpack_record(data)
        if codec in range(0x83f0,0x83f4):
            code={0x83f0:b"DXT1",0x83f1:b"DXT1",0x83f2:b"DXT3",0x83f3:b"DXT5"}[codec]
            alpha=codec!=0x83f0;depth=16 if code==b"DXT1" else 32;flags=8|int(alpha)
        else:
            image=image_from_record(data);payload=image.tobytes("raw","BGRA")
            code=struct.pack("<I",21);alpha=True;depth=32;flags=1
        # One complete original base mip. Runtime can generate a fresh mip chain.
        header=struct.pack("<II32s32sI4sHHBBBB",9,0x1102,encoded_name,bytes(32),
                           0x500,code,width,height,depth,1,4,flags)
        native=chunk(1,header+struct.pack("<I",len(payload))+payload)+chunk(3,b"")
        natives.append(chunk(0x15,native))
    return chunk(0x16,chunk(1,struct.pack("<HH",len(natives),2))+b"".join(natives)+chunk(3,b""))

def export(cache,plan,out,write_txd=False):
    bank=MobileTextures(cache,plan);out.mkdir(parents=True,exist_ok=True)
    rows={};errors=[];codec_counts=collections.Counter();fallbacks=[]
    unique={(r["source"],r["offset"],r["name"]):r for group in bank.dictionaries.values() for r in group}
    try:
        for index,(key,row) in enumerate(unique.items()):
            try:
                data,fallback=bank.supported_record(row)
                digest=hashlib.sha256(data).hexdigest();target=out/"images"/(digest+".png")
                target.parent.mkdir(exist_ok=True)
                if not target.exists():
                    image=image_from_record(data);image.save(target,optimize=False)
                else:image=Image.open(target)
                if fallback:fallbacks.append({"name":row["name"],"reason":fallback,"originalThumbnail":[image.width,image.height]})
                rows[row["name"]]={"source":row["source"],"offset":row["offset"],"bytes":row["bytes"],
                    "sourceSHA256":digest,"png":target.relative_to(out).as_posix(),
                    "width":image.width,"height":image.height}
                codec_counts[hex(struct.unpack_from("<H",data,2)[0])]+=1
            except (ValueError,OSError) as error:errors.append({"name":row["name"],"error":str(error)})
            if index%1000==0:print("textures",index,"/",len(unique),flush=True)
        if write_txd:
            for name,group in bank.dictionaries.items():
                if not group:continue
                target=out/"txd"/(name+".txd");target.parent.mkdir(exist_ok=True)
                try:target.write_bytes(pc_dictionary(bank,group))
                except (ValueError,OSError) as error:errors.append({"dictionary":name,"error":str(error)})
    finally:bank.close()
    report={"converted":len(rows),"requested":len(unique),"codecs":dict(codec_counts),"errors":errors,"thumbnailFallbacks":fallbacks,"textures":rows,
            "scope":"Source base-mip pixels converted; not a playable native package or rendered map"}
    (out/"textures.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    return report

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--cache",type=Path,required=True)
    p.add_argument("--plan",type=Path,required=True);p.add_argument("--out",type=Path,required=True)
    p.add_argument("--txd",action="store_true");a=p.parse_args()
    report=export(a.cache,json.loads(a.plan.read_text()),a.out,a.txd)
    print(json.dumps({k:v for k,v in report.items() if k!="textures"},indent=2))
