"""Convert real IPL/DFF placements to the native client's WRL2 world cells.

Uses the pinned AGPL ZGTA CPU DFF reader. No geometry is fabricated for a
missing model. Collision and native character/car families are separate stages.
"""
from pathlib import Path
from functools import lru_cache
import argparse, collections, hashlib, importlib.util, json, math, struct, sys
import numpy as np
from PIL import Image
from audit_barvikha_cache import world,archive_index

def original_materials(reader,data,chunk):
    if chunk is None:return []
    parts=reader.children(data,chunk)
    layout=reader.first(parts,1)
    if layout is None or layout[2]-layout[1]<4:raise ValueError("Missing RenderWare material-list struct")
    at,end=layout[1:];count=struct.unpack_from("<I",data,at)[0]
    if count>4096 or end-at!=4+4*count:raise ValueError("Invalid RenderWare material-list size")
    references=struct.unpack_from(f"<{count}i",data,at+4)
    chunks=[item for item in parts if item[0]==7]
    if len(chunks)!=references.count(-1):raise ValueError("RenderWare material chunk count mismatch")
    result=[];next_chunk=iter(chunks)
    for slot,reference in enumerate(references):
        # Face material indices address logical slots, not physical chunks.
        if 0<=reference<slot:
            result.append(result[reference]);continue
        if reference!=-1:raise ValueError("Invalid RenderWare material reference")
        parts=reader.children(data,next(next_chunk));info=reader.first(parts,1)
        rgba=data[info[1]+4:info[1]+8] if info else bytes([255]*4);name=""
        texture=reader.first(parts,6)
        if texture:
            names=[c for c in reader.children(data,texture) if c[0]==2]
            if names:name=data[names[0][1]:names[0][2]].split(b"\0")[0].decode("ascii").lower()
        result.append((rgba,name))
    return result

def rotation(instance):
    q=np.asarray(instance["rotation"],dtype=np.float64)
    norm=float(np.dot(q,q))
    if not math.isfinite(norm) or norm<1e-12:raise ValueError("Invalid IPL quaternion")
    if max(abs(q[0]),abs(q[1]))>0.05 or (instance["interior"]&0x200 and q[0]!=0 and q[1]!=0):
        x,y,z,w=q/math.sqrt(norm);x,y,z=-x,-y,-z
    else:
        angle=2*math.acos(max(-1,min(1,q[3])))
        if q[2]>=0:angle=-angle
        x,y,z,w=0,0,math.sin(angle/2),math.cos(angle/2)
    return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],
        [2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],
        [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])

def write_mesh(path,parts,names,cell_size,textures,root):
    count=sum(len(p[0]) for p in parts);index_count=sum(len(p[2]) for p in parts)
    if not 0<count<3_000_000 or not 0<index_count<3_000_000:raise ValueError(f"Native world geometry bound: {count} vertices / {index_count} indices")
    if len(names)>2048:raise ValueError("Native atlas verification bound")
    points=[];uvs=[];indices=[];tints=[];layers=[];offset=0
    for p,uv,idx,tint,texture in parts:
        # NativeWorldRenderer's camera, world shader and collision queries all
        # share GTA X/Y/Z (Z-up). The WRL2 container does not change axes.
        points.append(p)
        uvs.append(uv);indices.append(idx+offset);tints.append(tint)
        layers.append(np.full(len(p),names.index(texture),dtype="<u2"));offset+=len(p)
    points=np.concatenate(points).astype("<f4");uvs=np.concatenate(uvs).astype("<f4")
    indices=np.concatenate(indices).astype("<u4");tints=np.concatenate(tints).astype("u1")
    layer=np.concatenate(layers).astype("<u2")
    if count>=1_000_000:
        # Exact attribute identity only: no geometric tolerance/welding or decimation.
        records=np.ascontiguousarray(np.concatenate([np.ascontiguousarray(points).view('u1').reshape(count,12),
            np.ascontiguousarray(uvs).view('u1').reshape(count,8),tints,layer.view('u1').reshape(count,2)],axis=1))
        _,keep,remap=np.unique(records.view('V26').reshape(-1),return_index=True,return_inverse=True)
        points=points[keep];uvs=uvs[keep];tints=tints[keep];layer=layer[keep]
        indices=remap[indices].astype('<u4');count=len(points)
        if count>=1_000_000:raise ValueError(f"Native cell remains oversized after exact attribute indexing: {count}")
    if not np.isfinite(points).all() or not np.isfinite(uvs).all():raise ValueError("Non-finite world geometry")
    payload=struct.pack("<4sIII",b"WRL2",count,index_count,len(names))
    payload+=points.tobytes()+uvs.tobytes()+indices.tobytes()+tints.tobytes()+layer.tobytes()
    if count%2:payload+=bytes(2)
    dusk=tints.copy();dusk[:,3]=255
    payload+=dusk.tobytes()+bytes(len(names)*2)
    path.write_bytes(payload)
    columns=2048//cell_size
    image=Image.new("RGBA",(2048,math.ceil(len(names)/columns)*cell_size),(255,255,255,255))
    for index,name in enumerate(names):
        if not name:continue
        source=Image.open(root/textures[name]["png"]).convert("RGBA")
        tile=source.resize((cell_size,cell_size),Image.Resampling.LANCZOS)
        image.paste(tile,((index%columns)*cell_size,(index//columns)*cell_size))
        source.close()
    image.save(path.with_suffix(".png"),optimize=False)
    return {"layers":len(names),"triangles":index_count//3,"vertices":count,"blend":index_count,"sharp":0,
            "bytes":len(payload),"sha256":hashlib.sha256(payload).hexdigest()}

def main():
    p=argparse.ArgumentParser();p.add_argument("--cache",type=Path,required=True)
    p.add_argument("--decoded",type=Path,required=True);p.add_argument("--zgta",type=Path,required=True)
    p.add_argument("--textures",type=Path,required=True);p.add_argument("--out",type=Path,required=True)
    p.add_argument("--collisions",type=Path)
    p.add_argument("--cell",type=int,action="append",help="Explicit c-cell subset for bounded converter bring-up")
    a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
    spec=importlib.util.spec_from_file_location("zgta_models",a.zgta/"tools/assets/prepare_native_models.py")
    m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
    m.materials=lambda data,chunk:original_materials(m,data,chunk)
    placement_issues=[]
    definitions,instances=world(a.cache,placement_issues);archives=archive_index(a.decoded)
    texture_report=json.loads((a.textures/"textures.json").read_text());textures=texture_report["textures"]
    alpha={};model_errors={};missing_textures=set();repaired_uv={}
    def invisible(name):
        if not name:return False
        if name not in textures:missing_textures.add(name);raise ValueError("Missing texture: "+name)
        if name not in alpha:
            with Image.open(a.textures/textures[name]["png"]) as im:alpha[name]=im.convert("RGBA").getchannel("A").getextrema()[1]
        return alpha[name]==0
    @lru_cache(maxsize=128)
    def model(ident):
        definition=definitions[ident];candidates=archives.get(definition["name"]+".dff",[])
        for path,off,size in reversed(candidates):
            try:
                with path.open("rb") as f:f.seek(off);data=f.read(size)
                kind,length,_=struct.unpack_from("<III",data)
                if kind!=16 or length>len(data)-12:raise ValueError("Not a bounded DFF clump")
                data=data[:12+length];clump=m.first(list(m.chunks(data,0,len(data))),16)
                children=m.children(data,clump);frames=m.frame_list(data,m.first(children,14))
                geometries=[m.geometry(data,c) for c in m.children(data,m.first(children,26)) if c[0]==15]
                parts=[]
                for atomic in [c for c in children if c[0]==20]:
                    info=m.first(m.children(data,atomic),1);frame,geometry,flags,_=struct.unpack_from("<4I",data,info[1])
                    if not flags&4:continue
                    pts,faces,materials,prelit,uv=geometries[geometry]
                    points=np.array([m.transform(point,frames,frame) for point in pts],dtype=np.float64)
                    if not np.isfinite(points).all():raise ValueError("Non-finite source model positions")
                    uv=np.array(uv,dtype='<f4')
                    invalid=~np.isfinite(uv)
                    if invalid.any():
                        repaired_uv[str(ident)]={'name':definition['name'],'components':int(invalid.sum()),
                            'policy':'undefined UV components set to zero, matching the native WRL2 decoder; not recovered source UVs'}
                        uv=np.nan_to_num(uv,nan=0.0,posinf=0.0,neginf=0.0)
                    for material in sorted(set(face[3] for face in faces)):
                        rgba,texture=materials[material] if material<len(materials) else (bytes([255]*4),"")
                        if rgba[3]==0 or invisible(texture):continue
                        selected=np.array([face[:3] for face in faces if face[3]==material],dtype="<u4").reshape(-1)
                        vertices,remap=np.unique(selected,return_inverse=True)
                        tint=np.tile(np.frombuffer(rgba,dtype="u1"),(len(vertices),1)).astype("<u2")
                        if prelit is not None:tint=(tint*np.frombuffer(prelit,dtype="u1").reshape(-1,4)[vertices])//255
                        parts.append((points[vertices],uv[vertices],remap.astype("<u4"),tint.astype("u1"),texture))
                model_errors.pop(str(ident),None)
                return parts
            except (ValueError,IndexError,struct.error,TypeError) as error:model_errors[str(ident)]={"name":definition["name"],"reason":str(error)}
        return []
    collisions=json.loads((a.collisions/"collision-index.json").read_text())["models"] if a.collisions else {}
    @lru_cache(maxsize=128)
    def collider(name):
        record=collisions.get(name) or collisions.get(name[:22])
        if record is None:return None
        with np.load(a.collisions/record["file"]) as data:
            return data["points"],data["faces"],data["surfaces"],data["materials"]
    def cells_for(points,instance):
        low,high=points.min(axis=0),points.max(axis=0)
        xmin,ymin=np.clip(np.floor((low[:2]+3000)/375).astype(int),0,15)
        xmax,ymax=np.clip(np.floor((high[:2]+3000)/375).astype(int),0,15)
        prefix="c" if instance["interior"]&255 in (0,13) else "i"
        return [prefix+str(y*16+x) for y in range(ymin,ymax+1) for x in range(xmin,xmax+1)
                if a.cell is None or y*16+x in a.cell]
    assigned=collections.defaultdict(list);physical=collections.defaultdict(list);transparent=0;valid=0
    for instance in instances:
        matrix=rotation(instance);position=np.array(instance["position"],dtype=float)
        col=collider(definitions[instance["id"]]["name"]) if a.collisions else None
        if col is not None and len(col[1]):
            points=col[0]@matrix.T+position
            for key in cells_for(points,instance):physical[key].append(instance)
        parts=model(instance["id"])
        if not parts:transparent+=1;continue
        transformed=[(pts@matrix.T+position,uv,idx,tint,texture) for pts,uv,idx,tint,texture in parts]
        points=np.concatenate([part[0] for part in transformed])
        for key in cells_for(points,instance):assigned[key].append(instance)
        valid+=1
    output={}
    for key,rows in sorted(assigned.items()):
        parts=[]
        for instance in rows:
            matrix=rotation(instance);position=np.array(instance["position"],dtype=float)
            parts.extend((pts@matrix.T+position,uv,idx,tint,texture) for pts,uv,idx,tint,texture in model(instance["id"]))
        names=[""]+sorted(set(part[4] for part in parts)-{""})
        try:
            metadata=write_mesh(a.out/(key+".bin"),parts,names,128,textures,a.textures)
            if a.collisions:
                points=[];faces=[];surfaces=[];materials=[];count=0
                for instance in physical[key]:
                    col=collider(definitions[instance["id"]]["name"])
                    p,f,s,material=col
                    points.append(p@rotation(instance).T+np.array(instance["position"]))
                    faces.append(f+count);surfaces.append(s);materials.append(material);count+=len(p)
                pts=np.concatenate(points).astype("<f4") if points else np.empty((0,3),dtype="<f4")
                idx=np.concatenate(faces).astype("<u4") if faces else np.empty((0,3),dtype="<u4")
                surf=np.concatenate(surfaces).astype("u1") if surfaces else np.empty(0,dtype="u1")
                material=np.concatenate(materials).astype("u1") if materials else np.empty(0,dtype="u1")
                if len(pts)>=1_000_000 or len(idx)>=1_000_000:raise ValueError("Collision cell exceeds runtime bounds")
                blob=struct.pack("<4sIII",b"SCL2",len(pts),len(idx),1)+pts.tobytes()+idx.tobytes()+surf.tobytes()
                blob+=bytes((-len(surf))%4)+material.tobytes()
                (a.out/(key+".col.bin")).write_bytes(blob)
                metadata["collisionTriangles"]=len(idx)
            output[key]=dict(metadata,cell=int(key[1:]),placements=len(rows))
            print(key,metadata["vertices"],"vertices",len(names),"textures",flush=True)
        except ValueError as error:output[key]={"error":str(error)}
    report={"scope":"Actual source visual/collision cells; actor/vehicle runtime stages not yet included",
        "placementsRead":len(instances),"visibleSourcePlacements":valid,"invisibleOrUnsupportedPlacements":transparent,
        "modelIssues":model_errors,"missingTextures":sorted(missing_textures),"cells":output}
    report['invalidPlacementRows']=placement_issues;report['undefinedSourceUVs']=repaired_uv
    (a.out/"conversion-report.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
if __name__=="__main__":main()
