"""Convert real source ped/car/weapon meshes and original ANP3 animation tracks.

The pinned upstream AGPL exporters are reused with an explicit owner-local input
tree. No archived website data or external game resource downloads are used.
"""
from pathlib import Path
import argparse, hashlib, json, shutil, struct, sys
from audit_barvikha_cache import archive_index
from mobile_textures import MobileTextures,pc_dictionary
from prepare_barvikha_world import original_materials

def main():
    p=argparse.ArgumentParser();p.add_argument("--cache",type=Path,required=True)
    p.add_argument("--decoded",type=Path,required=True);p.add_argument("--zgta",type=Path,required=True)
    p.add_argument("--texture-plan",type=Path,required=True);p.add_argument("--out",type=Path,required=True)
    a=p.parse_args();sys.path.insert(0,str(a.zgta.resolve()))
    from tools.assets import prepare_native_models as models
    from tools.assets import prepare_native_animations as animations
    from tools.assets import prepare_native_skeletons as skeletons
    game=a.out/"game";out=game/"native/models";out.mkdir(parents=True,exist_ok=True)
    (game/"world").mkdir(parents=True,exist_ok=True)
    models.GAME=game;models.OUTPUT=out;animations.GAME=game;animations.OUTPUT=out
    skeletons.GAME=game;skeletons.OUTPUT=out
    models.materials=lambda data,chunk:original_materials(models,data,chunk)
    index=archive_index(a.decoded)
    bank=MobileTextures(a.cache,json.loads(a.texture_plan.read_text()))
    texture_rows={r["name"].lower():r for r in bank.dictionaries["game"]}
    peds={"7":"male01","8":"1chel_v_kepke"};vehicles={"411":"bugattidivo","420":"taxi"};weapons={"22":"colt45"}
    report={"models":{},"stage":"raw actor/animation conversion; vehicle rig/physics and complete runtime admission are separate"}
    for name in list(peds.values())+list(vehicles.values())+list(weapons.values()):
        candidates=index.get(name+".dff",[])
        if not candidates:raise ValueError("Missing actor: "+name)
        path,off,size=candidates[-1]
        with path.open("rb") as f:f.seek(off);data=f.read(size)
        kind,length,_=struct.unpack_from("<III",data)
        if kind!=16 or length>len(data)-12:raise ValueError("Unsupported actor DFF: "+name)
        data=data[:12+length];(game/(name+".dff")).write_bytes(data)
        root=models.first(list(models.chunks(data,0,len(data))),16)
        glist=models.first(models.children(data,root),26);texture_names=set()
        for geom in models.children(data,glist):
            if geom[0]!=15:continue
            materials=models.first(models.children(data,geom),8)
            texture_names.update(name for rgba,name in models.materials(data,materials) if name)
        missing=texture_names-texture_rows.keys()
        if missing:raise ValueError("Actor textures unavailable: "+name+" / "+", ".join(sorted(missing)))
        if name in vehicles.values() and 'vehiclelightson128' in texture_rows:
            texture_names.add('vehiclelightson128')
        dictionary=pc_dictionary(bank,[texture_rows[n] for n in sorted(texture_names)])
        (game/(name+".txd")).write_bytes(dictionary)
        vertices,triangles=models.convert(game/(name+".dff"),out/(name+".bin"),pedestrian=name in peds.values())
        report["models"][name]={"vertices":vertices,"triangles":triangles,"textures":len(texture_names),"sourceSHA256":hashlib.sha256(data).hexdigest()}
        print("actor",name,vertices,"vertices",triangles,"triangles",flush=True)
    bank.close()
    (out/"index.json").write_text(json.dumps({"peds":peds,"vehicles":vehicles,"weapons":weapons},separators=(",",":")),encoding="utf-8")
    shutil.copyfile(a.cache/"anim/ped.ifp",game/"world/pedanims.bin")
    blocks={"ped":skeletons.clip_names(game/"world/pedanims.bin")}
    archive=a.decoded/"anim/anim.img"
    with archive.open("rb") as f:
        head=f.read(8);assert head[:4]==b"VER2";count=struct.unpack_from("<I",head,4)[0];table=f.read(count*32)
        for at in range(0,len(table),32):
            off,size,packed,raw=struct.unpack_from("<IHH24s",table,at);name=raw.split(b"\0")[0].decode().lower()
            if not name.endswith(".ifp"):continue
            f.seek(off*2048);data=f.read((packed or size)*2048)
            if data[:4]!=b"ANP3":raise ValueError("Unsupported source animation: "+name)
            length=struct.unpack_from("<I",data,4)[0]+8
            if length>len(data):raise ValueError("Truncated source animation: "+name)
            block=name[:-4];target=game/"world"/("anim."+block+".bin");target.write_bytes(data[:length])
            blocks[block]=skeletons.clip_names(target)
    (game/"world/anims.json").write_text(json.dumps({"blocks":blocks}),encoding="utf-8")
    report["animations"]=skeletons.export_library()
    metadata={}
    for name in peds.values():
        metadata[name]=skeletons.export_skeleton(name)
        print("skeleton",name,metadata[name]["bones"],"bones",flush=True)
    (out/"skeletons.json").write_text(json.dumps(metadata,indent=2),encoding="utf-8")
    animations.init_worker();animations.write_pedestrian_metadata(list(peds.values()),animations.WORKER_CLIPS)
    (a.out/"actor-conversion-report.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(report,indent=2))
if __name__=="__main__":main()
