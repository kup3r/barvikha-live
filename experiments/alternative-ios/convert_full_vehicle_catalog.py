"""Run the real native vehicle/rider readers per authored model and report failures."""
from pathlib import Path
import argparse,json,shutil,subprocess

def run(converter,game,inputs,out,resume=None):
    converter=converter.resolve();game=game.resolve();inputs=inputs.resolve();out.mkdir(parents=True,exist_ok=True)
    rows=json.loads((inputs/'vehicles.json').read_text());single=inputs/'single';single.mkdir(exist_ok=True)
    for name in ['vehicles.ide','handling.cfg','carcols.dat']:shutil.copy2(inputs/name,single/name)
    tables={name:dict(version=1,models={}) for name in ['vehicles.physics','riders','seating']}
    report=dict(requested=len(rows),converted=[],errors=[],scope='Native DFF/TXD/physics/rig/rider CPU conversion; no iPhone or drive test')
    if resume:
        previous=json.loads((resume/'full-vehicle-evidence/full-native-vehicles.json').read_text())
        native=resume/'stage/game/native'
        accepted={(r['id'],r['model']) for r in rows}
        report['converted']=[r for r in previous['converted'] if (r['id'],r['model']) in accepted]
        identifiers={str(r['id']) for r in report['converted']}
        for name,table in tables.items():
            old=json.loads((native/(name+'.json')).read_text())['models']
            table['models'].update({k:v for k,v in old.items() if k in identifiers})
        for row in report['converted']:
            name=row['model']
            if '/' in name or '\\' in name or '..' in name:raise ValueError('Unsafe source model name')
            for suffix in ['.bin','.png','.rig.bin','.rig.png','.rig.normals.bin','.rig.json']:
                shutil.copy2(native/'models'/(name+suffix),game/'native/models'/(name+suffix))
        print('Reusing validated native families:',len(report['converted']),flush=True)
    completed={(r['id'],r['model']) for r in report['converted']}
    for i,row in enumerate(rows):
        if (row['id'],row['model']) in completed:continue
        (single/'vehicles.json').write_text(json.dumps([row]))
        process=subprocess.run([str(converter),str(game),str(single)],capture_output=True,text=True)
        (out/(str(row['id'])+'.log')).write_text(process.stdout+process.stderr)
        if process.returncode:
            report['errors'].append({**row,'returnCode':process.returncode,'reason':(process.stdout+process.stderr)[-3000:]})
        else:
            for name,table in tables.items():table['models'].update(json.loads((game/'native'/(name+'.json')).read_text())['models'])
            report['converted'].append(row)
        (out/'full-native-vehicles.json').write_text(json.dumps(report,indent=2)+'\n')
        for name,table in tables.items():(game/'native'/(name+'.json')).write_text(json.dumps(table,separators=(',',':')))
        if i%10==0:print('Native vehicles',i+1,'/',len(rows),'ready',len(report['converted']),'issues',len(report['errors']),flush=True)
    for name,table in tables.items():(game/'native'/(name+'.json')).write_text(json.dumps(table,separators=(',',':')))
    (game/'native/models/full-vehicles-index.json').write_text(json.dumps({str(r['id']):r['model'] for r in report['converted']},indent=2))
    print('Finished native families:',len(report['converted']),'ready;',len(report['errors']),'issues',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ['converter','game','inputs','out']:p.add_argument('--'+name,type=Path,required=True)
    p.add_argument('--resume',type=Path)
    a=p.parse_args();run(a.converter,a.game,a.inputs,a.out,a.resume)
