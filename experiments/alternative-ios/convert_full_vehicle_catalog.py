"""Run the real native vehicle/rider readers per authored model and report failures."""
from pathlib import Path
import argparse,json,shutil,subprocess

def run(converter,game,inputs,out):
    converter=converter.resolve();game=game.resolve();inputs=inputs.resolve();out.mkdir(parents=True,exist_ok=True)
    rows=json.loads((inputs/'vehicles.json').read_text());single=inputs/'single';single.mkdir(exist_ok=True)
    for name in ['vehicles.ide','handling.cfg','carcols.dat']:shutil.copy2(inputs/name,single/name)
    tables={name:dict(version=1,models={}) for name in ['vehicles.physics','riders','seating']}
    report=dict(requested=len(rows),converted=[],errors=[],scope='Native DFF/TXD/physics/rig/rider CPU conversion; no iPhone or drive test')
    for i,row in enumerate(rows):
        (single/'vehicles.json').write_text(json.dumps([row]))
        process=subprocess.run([str(converter),str(game),str(single)],capture_output=True,text=True)
        (out/(str(row['id'])+'.log')).write_text(process.stdout+process.stderr)
        if process.returncode:
            report['errors'].append({**row,'returnCode':process.returncode,'reason':(process.stdout+process.stderr)[-3000:]})
        else:
            for name,table in tables.items():table['models'].update(json.loads((game/'native'/(name+'.json')).read_text())['models'])
            report['converted'].append(row)
        (out/'full-native-vehicles.json').write_text(json.dumps(report,indent=2)+'\n')
        if i%10==0:print('Native vehicles',i+1,'/',len(rows),'ready',len(report['converted']),'issues',len(report['errors']),flush=True)
    for name,table in tables.items():(game/'native'/(name+'.json')).write_text(json.dumps(table,separators=(',',':')))
    (game/'native/models/full-vehicles-index.json').write_text(json.dumps({str(r['id']):r['model'] for r in report['converted']},indent=2))
    print('Finished native families:',len(report['converted']),'ready;',len(report['errors']),'issues',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ['converter','game','inputs','out']:p.add_argument('--'+name,type=Path,required=True)
    a=p.parse_args();run(a.converter,a.game,a.inputs,a.out)
