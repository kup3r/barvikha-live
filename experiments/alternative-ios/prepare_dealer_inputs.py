"""Resolve exact model-name joins only; ambiguous Camry generation stays closed."""
from pathlib import Path
import argparse,json,shutil

DEALER_MODELS={15091:400,15055:401,15110:402,15021:404,15115:405}

def prepare(stage):
    target=stage/'dealer';inputs=target/'inputs';game=target/'game';inputs.mkdir(parents=True,exist_ok=True);game.mkdir(exist_ok=True)
    rows=json.loads((stage/'inputs/vehicles.json').read_text())
    selected=[r for r in rows if r['id'] in DEALER_MODELS];assert len(selected)==len(DEALER_MODELS)
    (inputs/'vehicles.json').write_text(json.dumps(selected,indent=2))
    for name in ['vehicles.ide','handling.cfg','carcols.dat']:shutil.copy2(stage/'inputs'/name,inputs/name)
    for row in selected:
        for suffix in ['.dff','.txd']:shutil.copy2(stage/'game'/(row['model']+suffix),game/(row['model']+suffix))
    (game/'native/models').mkdir(parents=True,exist_ok=True)
    shutil.copy2(stage/'game/native/models/animations.clips.bin',game/'native/models/animations.clips.bin')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('stage',type=Path);a=p.parse_args();prepare(a.stage)
