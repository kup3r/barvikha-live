"""Add authored coarse surface audio classes required by physical cell admission.

Raw COL materials and tyre/adhesion classes remain unchanged. The category order
matches the pinned engine's NativeOriginalFootSFX.categories; IDs outside the
authored surfinfo table are explicitly unknown (-1).
"""
from pathlib import Path
import argparse,hashlib,json

def rows(path):
    return [f for line in path.read_text(encoding='ascii').splitlines() if (f:=line.split('#')[0].split())]

def prepare(cache,root):
    audio_path=cache/'data/surfaud.dat';info_path=cache/'data/surfinfo.dat'
    audio=rows(audio_path);info=rows(info_path);categories=[0,1,2,3,4,7,6,1,5]
    sounds={}
    for row in audio:
        if len(row)!=10 or any(v not in ['0','1'] for v in row[1:]):raise ValueError('Invalid source surface audio row')
        selected=[i for i,v in enumerate(row[1:]) if v=='1']
        if len(selected)>1 or row[0] in sounds:raise ValueError('Ambiguous source surface audio')
        sounds[row[0]]=categories[selected[0]] if selected else 0
    names=[r[0] for r in info]
    if not 1<=len(names)<=256 or len(set(names))!=len(names) or set(names)!=set(sounds):raise ValueError('Surface identity/count mismatch')
    classes=[sounds[name] for name in names]+[-1]*(256-len(names))
    path=root/'game/native/vehicles.physics.json';document=json.loads(path.read_bytes())
    document['materialClasses']=classes
    document['materialClassesSource']=dict(surfinfoSHA256=hashlib.sha256(info_path.read_bytes()).hexdigest(),
        surfaudSHA256=hashlib.sha256(audio_path.read_bytes()).hexdigest(),authoredEntries=len(names),
        rule='NativeOriginalFootSFX surfaud category order; unassigned IDs are -1; raw COL materials preserved')
    path.write_text(json.dumps(document,separators=(',',':'))+'\n',encoding='utf-8')
    print('Physical cell material classes:',len(classes),'authored:',len(names))
    return document['materialClassesSource']

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--root',type=Path,required=True)
    a=p.parse_args();prepare(a.cache,a.root)
