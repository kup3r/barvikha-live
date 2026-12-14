"""Read the actual Barvikha world and test referenced decoded DFFs.

Reports metadata only. No missing asset receives substitute geometry.
"""
from pathlib import Path
import argparse, collections, hashlib, importlib.util, json, re, struct, time

def world(cache, issues=None):
    issues=[] if issues is None else issues
    files={p.relative_to(cache).as_posix().lower():p for p in cache.rglob("*") if p.is_file()}
    references=[]
    for config in ["data/default.dat","samp/gta.dat"]:
        for line in files[config].read_text(encoding="utf-8",errors="replace").splitlines():
            parts=line.split("#",1)[0].strip().split()
            if parts and parts[0].upper() in ["IDE","IPL"]:
                name=parts[-1].replace("\\","/").lower()
                if name not in files: raise ValueError("Missing map reference: "+name)
                references.append((parts[0].upper(),name,files[name]))
    models={};instances=[]
    for kind,name,path in references:
        section=""
        for number,line in enumerate(path.read_text(encoding="utf-8",errors="replace").splitlines(),1):
            line=line.split("#",1)[0].strip()
            if not line:continue
            if "," not in line:section=line.lower();continue
            row=[s.strip() for s in line.split(",")]
            if kind=="IDE" and section in ["objs","tobj","anim","cars","peds","weap","hier"]:
                ident=int(row[0]);models[ident]={"id":ident,"name":row[1].lower(),"txd":row[2].lower(),
                    "kind":section,"source":name,"line":number,"row":row}
            elif kind=="IPL" and section=="inst":
                row=re.split(r"[\s,]+",line)
                try:
                    if len(row)!=11:raise ValueError("Unsupported instance layout")
                    instances.append({"id":int(row[0]),"name":row[1].lower(),"interior":int(row[2]),
                        "position":list(map(float,row[3:6])),"rotation":list(map(float,row[6:10])),
                        "lod":int(row[10]),"source":name,"line":number})
                except ValueError as error:
                    issues.append({"source":name,"line":number,"error":str(error)})
    return models,instances

def archive_index(root):
    result={}
    # Match the launcher's order: later supplemental archives can replace names.
    for path in sorted(root.rglob("*.img")):
        with path.open("rb") as stream:
            head=stream.read(8)
            if head[:4]!=b"VER2":continue
            count=struct.unpack_from("<I",head,4)[0]
            if count>100_000 or 8+count*32>path.stat().st_size:raise ValueError("Invalid IMG directory")
            table=stream.read(32*count)
        for at in range(0,len(table),32):
            off,allocated,archive_size,raw=struct.unpack_from("<IHH24s",table,at)
            name=raw.split(b"\0")[0].decode("ascii").lower()
            if name.endswith(".dff"):
                size=(archive_size or allocated)*2048
                result.setdefault(name,[]).append((path,off*2048,size))
    return result

def inspect_dff(reader,path,offset,size):
    with path.open("rb") as stream:stream.seek(offset);data=stream.read(size)
    if len(data)!=size or size<12:raise ValueError("Truncated IMG member")
    kind,length,version=struct.unpack_from("<III",data)
    if kind!=16 or length>len(data)-12:raise ValueError("Not a bounded RenderWare clump")
    data=data[:12+length];root=reader.first(list(reader.chunks(data,0,len(data))),16)
    parts=reader.children(data,root);frames=reader.first(parts,14);geometries=reader.first(parts,26)
    if frames is None or geometries is None:raise ValueError("Missing frames/geometries")
    parsed=[reader.geometry(data,c) for c in reader.children(data,geometries) if c[0]==15]
    if not parsed:raise ValueError("No drawable geometry")
    return {"frames":len(reader.frame_list(data,frames)),"vertices":sum(len(g[0]) for g in parsed),
        "triangles":sum(len(g[1]) for g in parsed),"geometries":len(parsed),
        "materials":sorted(set(material[1] for g in parsed for material in g[2] if material[1]))}

def main():
    p=argparse.ArgumentParser();p.add_argument("--cache",type=Path,required=True)
    p.add_argument("--decoded",type=Path,required=True);p.add_argument("--zgta",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True);args=p.parse_args()
    started=time.monotonic()
    source=args.zgta/"tools/assets/prepare_native_models.py"
    spec=importlib.util.spec_from_file_location("zgta_models",source)
    reader=importlib.util.module_from_spec(spec);spec.loader.exec_module(reader)
    issues=[]
    models,instances=world(args.cache,issues);archives=archive_index(args.decoded)
    counts=collections.Counter(i["id"] for i in instances);results={};errors=[]
    for n,(ident,placements) in enumerate(counts.items()):
        definition=models[ident];name=definition["name"];candidates=archives.get(name+".dff",[])
        attempts=[];accepted=None
        for path,offset,size in reversed(candidates):
            try:
                value=inspect_dff(reader,path,offset,size)
                accepted=dict(value,archive=path.relative_to(args.decoded).as_posix(),offset=offset,bytes=size);break
            except (ValueError,struct.error,IndexError,TypeError) as error:
                attempts.append({"archive":path.relative_to(args.decoded).as_posix(),"reason":str(error)})
        row={"id":ident,"name":name,"placements":placements,"source":definition["source"]}
        if accepted:row.update(status="PASS",**accepted)
        else:row.update(status="FAIL",attempts=attempts);errors.append(row)
        results[str(ident)]=row
        if n%500==0:print(f"inspected {n}/{len(counts)} models",flush=True)
    out={"worldDefinitions":len(models),"worldPlacements":len(instances),"uniquePlacedModels":len(counts),
         "acceptedModels":sum(r["status"]=="PASS" for r in results.values()),
         "acceptedPlacements":sum(r["placements"] for r in results.values() if r["status"]=="PASS"),
         "positionRange":[[min(i["position"][axis] for i in instances),max(i["position"][axis] for i in instances)] for axis in range(3)],
         "invalidPlacementRows":issues,"failedModels":errors,"results":results,"seconds":round(time.monotonic()-started,2),
         "scope":"Upstream Python DFF decoder only; not native rendering, animation, collision or gameplay acceptance"}
    args.out.parent.mkdir(parents=True,exist_ok=True);args.out.write_text(json.dumps(out,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({k:v for k,v in out.items() if k not in ["results","failedModels"]},indent=2))
if __name__=="__main__":main()
