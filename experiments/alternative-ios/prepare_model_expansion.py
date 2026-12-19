"""Bundle admitted skin families as a delta to the unchanged public base cache.

The complete manifest retains every base resource. Only changed/new blobs are
bundled; NativeResourceStore reuses and re-verifies base blobs before one atomic
runtime admission. Never edits or uploads the existing public cache/release.
"""
from pathlib import Path
import argparse, hashlib, json, math, urllib.request, zipfile
from validate_prepared_cpu import mesh,bind_pose,rig
from prepare_dealer_inputs import DEALER_MODELS


def build(stage,admission,base_archive,output,vehicles=None):
    here=Path(__file__).resolve().parent;spec=json.loads((here/'public-cache.json').read_text())
    if not base_archive.exists():urllib.request.urlretrieve(spec['url'],base_archive)
    with base_archive.open('rb') as stream:assert hashlib.file_digest(stream,'sha256').hexdigest()==spec['sha256']
    proof=json.loads(admission.read_text());assert proof['status'] in ['PASS','PASS_WITH_EXPLICIT_EXCLUSIONS']
    models=stage/'game/native/models';meta=json.loads((models/'pedestrians.json').read_text())
    extra={};tested=[]
    with zipfile.ZipFile(base_archive) as archive:
        base=json.loads(archive.read('zgta-resources.json'));assert base['contentID']==spec['contentID']
        rows={r['path']:r for r in base['resources']}
        def read(path):
            r=rows[path];data=archive.read('blobs/'+r['sha256'])
            assert len(data)==r['bytes'] and hashlib.sha256(data).hexdigest()==r['sha256'];return data
        def insert(path,data):
            digest=hashlib.sha256(data).hexdigest();rows[path]=dict(path=path,bytes=len(data),sha256=digest,required=True);extra[digest]=data
        def document(path,value):insert(path,(json.dumps(value,separators=(',',':'),ensure_ascii=False)+'\n').encode())
        index=json.loads(read('game/native/models/index.json'))
        skins=json.loads(read('game/native/samp-skins.json'))
        pedestrians=json.loads(read('game/native/models/pedestrians.json'))
        existing={r['legacyID'] for r in skins['skins']}
        for row in proof['accepted']:
            ident,name=row['id'],row['model']
            if ident in existing:continue # Preserve verified legacy default7 and existing skin8.
            points,_,_=mesh(models/(name+'.bin'),8)
            error=bind_pose(models/(name+'.skel.bin'),points)
            assert hashlib.sha256((models/(name+'.skel.bin')).read_bytes()).hexdigest()==row['skeletonSHA256']
            assert name in meta
            for suffix in ['.bin','.png','.skel.bin']:insert('game/native/models/'+name+suffix,(models/(name+suffix)).read_bytes())
            index['peds'][str(ident)]=name;pedestrians[name]=meta[name]
            skins['skins'].append(dict(legacyID=ident,nativeID=ident,model=name))
            tested.append(dict(id=ident,model=name,bindError=error))
        skins['skins'].sort(key=lambda r:r['legacyID'])
        vehicle_tested=[]
        if vehicles:
            vehicle_index=json.loads((vehicles/'models/full-vehicles-index.json').read_text())
            tables={name:json.loads(read('game/native/'+name+'.json')) for name in ['vehicles.physics','riders','seating']}
            converted={name:json.loads((vehicles/(name+'.json')).read_text()) for name in tables}
            for source_id,runtime_id in DEALER_MODELS.items():
                source=str(source_id);runtime=str(runtime_id);name=vehicle_index[source]
                points,_,_=mesh(vehicles/'models'/(name+'.bin'),8)
                error=rig(vehicles/'models'/(name+'.rig.json'),points)
                for suffix in ['.bin','.png','.rig.bin','.rig.png','.rig.normals.bin']:
                    insert('game/native/models/'+name+suffix,(vehicles/'models'/(name+suffix)).read_bytes())
                document_row=json.loads((vehicles/'models'/(name+'.rig.json')).read_text());assert document_row['id']==source_id
                document_row['id']=runtime_id;document('game/native/models/'+name+'.rig.json',document_row)
                for key,table in tables.items():
                    row=converted[key]['models'][source]
                    if key=='vehicles.physics':assert row['id']==source_id;row['id']=runtime_id
                    table['models'][runtime]=row
                index['vehicles'][runtime]=name
                vehicle_tested.append(dict(sourceID=source_id,runtimeID=runtime_id,model=name,restError=error))
            for key,table in tables.items():document('game/native/'+key+'.json',table)
        document('game/native/models/index.json',index);document('game/native/samp-skins.json',skins)
        document('game/native/models/pedestrians.json',pedestrians)
    resources=sorted(rows.values(),key=lambda r:r['path'])
    # Explicit NUL + literal1; Python's octal escape is deliberately avoided.
    stamp=hashlib.sha256(b'zgta-prepared-v1\n')
    for r in resources:stamp.update((r['path']+'\0'+str(r['bytes'])+'\0'+r['sha256']+'\0'+'1\n').encode())
    manifest=dict(schema=1,profile='zgta-prepared-v1',contentID=stamp.hexdigest(),resources=resources)
    output.mkdir(parents=True,exist_ok=True);path=output/'Barvikha-model-expansion.zip'
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=3) as archive:
        archive.writestr('zgta-resources.json',(json.dumps(manifest,separators=(',',':'))+'\n').encode())
        for digest,data in sorted(extra.items()):archive.writestr('blobs/'+digest,data)
    with zipfile.ZipFile(path) as archive:assert archive.testzip() is None
    result=dict(schema=1,filename=path.name,bytes=path.stat().st_size,sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                baseContentID=base['contentID'],contentID=manifest['contentID'],skinCount=len(index['peds']),
                vehicleCount=len(index['vehicles']),newSkins=len(tested),expandedBytes=sum(r['bytes'] for r in resources))
    (output/'model-expansion.json').write_text(json.dumps(result,indent=2)+'\n')
    (output/'model-expansion-validation.json').write_text(json.dumps(dict(status='PASS',
        scope='Full native Swift idle/walk/run proof plus exact mesh/atlas/SKN1 bind validation, no iPhone/GPU test',
        baseUnchanged=True,rejected=proof['rejected'],skins=tested,vehicles=vehicle_tested,package=result),indent=2)+'\n')
    print(json.dumps(result,indent=2))


if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['stage','admission','base-archive','output']:p.add_argument('--'+key,type=Path,required=True)
    p.add_argument('--vehicles',type=Path)
    a=p.parse_args();build(a.stage,a.admission,a.base_archive,a.output,a.vehicles)
