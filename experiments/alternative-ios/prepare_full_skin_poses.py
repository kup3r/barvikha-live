"""Materialize actual stored poses for the full staged skin catalogue."""
from pathlib import Path
import argparse,json,shutil,sys
from prepare_skin_bind import prepare

def run(root,engine,base,retry=False):
    models=root/'game/native/models';index=json.loads((models/'index.json').read_text())
    metadata=models/'pedestrians.json'
    if not metadata.exists():metadata.write_text('{}')
    shutil.copy2(base/'game/native/models/animations.clips.bin',models/'animations.clips.bin')
    sys.path.insert(0,str(engine.resolve()))
    from tools.assets import prepare_native_animations as animation
    clips=animation.clips_from_anp3(root/'game/world/pedanims.bin',('idle_stance','car_sit','car_getin_lhs','car_getout_lhs'))
    report=dict(models={},errors=[],stage='CPU pose adaptation; full native runtime admission still required')
    if retry and (root/'full-skin-pose-report.json').exists():
        report=json.loads((root/'full-skin-pose-report.json').read_text())
        report['errors']=[]
    pending=sorted(set(index['peds'].values())-report['models'].keys())
    for i,name in enumerate(pending):
        try:report['models'].update(prepare(root,engine,names=[name],source_clips=clips))
        except Exception as error:report['errors'].append(dict(model=name,error=str(error)))
        if i%20==0:print('skin poses',i,'ready',len(report['models']),'issues',len(report['errors']),flush=True)
    (root/'full-skin-pose-report.json').write_text(json.dumps(report,indent=2)+'\n')
    print('Pose pass:',len(report['models']),'ready;',len(report['errors']),'issues',flush=True)
    return report

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--engine',type=Path,required=True);p.add_argument('--base',type=Path,required=True)
    p.add_argument('--retry',action='store_true')
    a=p.parse_args();run(a.root,a.engine,a.base,a.retry)
