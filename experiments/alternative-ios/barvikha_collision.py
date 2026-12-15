"""Original COLL/COL2/COL3 volumes -> bounded native SCL2 triangles.

Layout reference: pinned ZGTA NativeRenderWareCollision.swift, AGPL-3.0.
Boxes are exact; spheres are tessellated from their actual center/radius.
"""
from pathlib import Path
import argparse, collections, hashlib, json, math, struct
import numpy as np

def collection(data):
    at=0
    while at+32<=len(data):
        if data[at:at+4]==bytes(4):
            # Some owner cache collections align successive intact models.
            # Skip only zero padding; the next model must still have a complete
            # known signature/length/name and independently validated geometry.
            while at<len(data) and data[at]==0:at+=1
            if at==len(data):break
            if data[at:at+4] not in [b"COLL",b"COL2",b"COL3"]:
                raise ValueError("Unknown nonzero data after COL padding")
            continue
        version,size=struct.unpack_from("<4sI",data,at);end=at+8+size
        if version not in [b"COLL",b"COL2",b"COL3"] or size<64 or end>len(data):
            raise ValueError("Invalid/unsupported COL model")
        name=data[at+8:at+30].split(b"\0")[0].decode("ascii").lower()
        ident=struct.unpack_from("<H",data,at+30)[0]
        yield name,ident,version,data[at:end]
        at=end

def decode(version,data):
    points=[];faces=[];surfaces=[];materials=[]
    def exact(offset,count):
        if offset<0 or count<0 or offset+count>len(data):raise ValueError("COL section outside model")
        return data[offset:offset+count]
    def box(lo,hi,surface):
        start=len(points);points.extend([(x,y,z) for x in [lo[0],hi[0]] for y in [lo[1],hi[1]] for z in [lo[2],hi[2]]])
        triangles=[(0,1,3),(0,3,2),(4,6,7),(4,7,5),(0,4,5),(0,5,1),
                   (2,3,7),(2,7,6),(0,2,6),(0,6,4),(1,5,7),(1,7,3)]
        faces.extend(tuple(start+i for i in row) for row in triangles);surfaces.extend([surface[1]]*12);materials.extend([surface[0]]*12)
    def sphere(center,radius,surface):
        if radius<0:raise ValueError("Negative collision sphere")
        start=len(points);rings,columns=8,12
        for ring in range(rings+1):
            angle=math.pi*ring/rings
            for col in range(columns):
                azimuth=2*math.pi*col/columns
                points.append((center[0]+radius*math.sin(angle)*math.cos(azimuth),
                               center[1]+radius*math.sin(angle)*math.sin(azimuth),center[2]+radius*math.cos(angle)))
        for ring in range(rings):
            for col in range(columns):
                a=start+ring*columns+col;b=start+ring*columns+(col+1)%columns;c=a+columns;d=b+columns
                for row in [(a,c,b),(b,c,d)]:faces.append(row);surfaces.append(surface[1]);materials.append(surface[0])
    if version==b"COLL":
        at=72;count=struct.unpack("<I",exact(at,4))[0];at+=4
        if count>65535:raise ValueError("COL sphere count")
        for _ in range(count):
            radius,x,y,z,s,_,_,light=struct.unpack("<4f4B",exact(at,20));at+=20;sphere((x,y,z),radius,(s,light))
        if struct.unpack("<I",exact(at,4))[0]!=0:raise ValueError("Unsupported COL lines")
        at+=4;count=struct.unpack("<I",exact(at,4))[0];at+=4
        if count>65535:raise ValueError("COL box count")
        for _ in range(count):
            row=struct.unpack("<6f4B",exact(at,28));at+=28;box(row[:3],row[3:6],(row[6],row[9]))
        count=struct.unpack("<I",exact(at,4))[0];at+=4
        if count>1_000_000:raise ValueError("COL vertex count")
        start=len(points);points.extend(struct.iter_unpack("<3f",exact(at,count*12)));at+=count*12
        count=struct.unpack("<I",exact(at,4))[0];at+=4
        if count>1_000_000:raise ValueError("COL face count")
        for row in struct.iter_unpack("<3I4B",exact(at,count*16)):
            faces.append(tuple(start+i for i in row[:3]));surfaces.append(row[6]);materials.append(row[3])
    else:
        ns,nb,nf,lines,_=struct.unpack("<3H2B",exact(72,8))
        flags,so,bo,lo,vo,fo,po=struct.unpack("<7I",exact(80,28))
        if lines or po:raise ValueError("Unsupported modern COL lines/planes")
        for row in struct.iter_unpack("<4f4B",exact(so+4,ns*20) if ns else b""):sphere(row[:3],row[3],(row[4],row[7]))
        for row in struct.iter_unpack("<6f4B",exact(bo+4,nb*28) if nb else b""):box(row[:3],row[3:6],(row[6],row[9]))
        raw_faces=list(struct.iter_unpack("<3H2B",exact(fo+4,nf*8) if nf else b""))
        count=max((max(row[:3]) for row in raw_faces),default=-1)+1
        start=len(points)
        points.extend(tuple(v/128 for v in row) for row in struct.iter_unpack("<3h",exact(vo+4,count*6) if count else b""))
        for row in raw_faces:faces.append(tuple(start+i for i in row[:3]));surfaces.append(row[4]);materials.append(row[3])
    p=np.array(points,dtype="<f4").reshape(-1,3);f=np.array(faces,dtype="<u4").reshape(-1,3)
    if len(p)>1_000_000 or len(f)>1_000_000 or not np.isfinite(p).all():raise ValueError("COL geometry bound")
    if len(f) and (not len(p) or int(f.max())>=len(p)):raise ValueError("COL triangle index outside vertices")
    return p,f,np.array(surfaces,dtype="u1"),np.array(materials,dtype="u1")

def archive_members(path):
    with path.open("rb") as stream:
        head=stream.read(8)
        if head[:4]!=b"VER2":return
        count=struct.unpack_from("<I",head,4)[0]
        if count>100_000:raise ValueError("IMG count bound")
        table=stream.read(count*32)
        for at in range(0,len(table),32):
            off,size,packed,name=struct.unpack_from("<IHH24s",table,at)
            name=name.split(b"\0")[0].decode("ascii").lower()
            if not name.endswith(".col"):continue
            size=(packed or size)*2048
            if size>64*1024*1024:raise ValueError("COL member bound")
            stream.seek(off*2048);yield name,stream.read(size)

def main():
    p=argparse.ArgumentParser();p.add_argument("--decoded",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True);a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
    result={};errors=[];versions=collections.Counter()
    paths=sorted(a.decoded.rglob("*.img"),key=lambda p:(p.name.lower()=="sampcol.img",p.as_posix()))
    for path in paths:
        for member,data in archive_members(path):
            try:
                for name,ident,version,raw in collection(data):
                    pts,faces,surfaces,materials=decode(version,raw);digest=hashlib.sha256(raw).hexdigest()
                    out=a.out/(digest+".npz")
                    current=False
                    if out.exists():
                        with np.load(out) as previous:current='materials' in previous
                    if not current:np.savez_compressed(out,points=pts,faces=faces,surfaces=surfaces,materials=materials)
                    result[name]={"id":ident,"file":out.name,"vertices":len(pts),"triangles":len(faces),
                        "source":path.relative_to(a.decoded).as_posix()+"/"+member,"sha256":digest,"version":version.decode()}
                    versions[version.decode()]+=1
            except (ValueError,struct.error,UnicodeError) as error:
                errors.append({"source":path.relative_to(a.decoded).as_posix()+"/"+member,"reason":str(error)})
    report={"schema":2,"models":result,"errors":errors,"versions":dict(versions)}
    (a.out/"collision-index.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"models":len(result),"errors":errors,"versions":dict(versions)},indent=2))
if __name__=="__main__":main()
