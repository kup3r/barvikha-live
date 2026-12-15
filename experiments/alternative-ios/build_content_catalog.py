"""Keep source inventory, CPU conversion and runtime admission distinct."""
from pathlib import Path
import argparse,collections,json

def build(actors,poses,vehicles,output):
    a=json.loads(actors.read_text());p=json.loads(poses.read_text());v=json.loads(vehicles.read_text())
    source_errors={(r['kind'],r['id']):r for r in a['errors']}
    converted={r['id']:r for r in v['converted']}
    conversion_errors={r['id']:r for r in v['errors']}
    pose_errors={r['model']:r['error'] for r in p['errors']}
    result=dict(scope='Source catalogue and CPU staging only; not an installed runtime profile',
                runtimeAdmission=False,skins=[],vehicles=[])
    for kind,key in [('peds','skins'),('vehicles','vehicles')]:
        rows={r['id']:r for r in a[key]}
        rows.update({ident:r for (group,ident),r in source_errors.items() if group==kind})
        for ident,row in sorted(rows.items()):
            name=row['model'];entry=dict(id=ident,model=name,sourceResolved=(kind,ident) not in source_errors)
            if not entry['sourceResolved']:entry['sourceIssue']=row['error']
            if kind=='peds':
                entry['originalIdlePoseChecked']=name in p['models']
                if name in pose_errors:entry['poseIssue']=pose_errors[name]
            else:
                entry['nativeCPUConverted']=ident in converted
                if ident in conversion_errors:entry['conversionIssue']=conversion_errors[ident]['reason'].strip()
            result[key].append(entry)
    assert len(result['skins'])==a['sourceSkins'] and len(result['vehicles'])==a['sourceVehicles']
    result['counts']=dict(sourceSkins=len(result['skins']),stagedSkins=sum(r['sourceResolved'] for r in result['skins']),
        uprightIdlePoses=sum(r['originalIdlePoseChecked'] for r in result['skins']),sourceVehicles=len(result['vehicles']),
        stagedVehicleInputs=sum(r['sourceResolved'] for r in result['vehicles']),
        nativeCPUVehicles=sum(r['nativeCPUConverted'] for r in result['vehicles']))
    output.parent.mkdir(parents=True,exist_ok=True);output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(result['counts'])

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for key in ['actors','poses','vehicles','output']:parser.add_argument('--'+key,type=Path,required=True)
    args=parser.parse_args();build(args.actors,args.poses,args.vehicles,args.output)
