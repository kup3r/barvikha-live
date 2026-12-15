"""Rebuild only SCL2 cells, preserving source lighting and material separately."""
from pathlib import Path
from functools import lru_cache
import argparse,collections,json,struct
import numpy as np
from audit_barvikha_cache import world
from prepare_barvikha_world import rotation

def refresh(cache,root,collisions):
    game=root/'game';out=game/'world';index=json.loads((out/'index.json').read_text())
    names={'c'+str(r['cell']) for r in index['detail']['cells']}|{'i'+str(r['cell']) for r in index['inside']['cells']}
    catalog=json.loads((collisions/'collision-index.json').read_text())
    if catalog.get('schema')!=2:raise ValueError('Collision source lighting/material schema is not current')
    models=catalog['models'];definitions,instances=world(cache);assigned=collections.defaultdict(list)
    @lru_cache(maxsize=128)
    def read(name):
        item=models.get(name) or models.get(name[:22])
        if item is None:return None
        with np.load(collisions/item['file']) as d:return d['points'],d['faces'],d['surfaces'],d['materials']
    for instance in instances:
        col=read(definitions[instance['id']]['name'])
        if col is None or not len(col[1]):continue
        points=col[0]@rotation(instance).T+np.array(instance['position'])
        lo,hi=points.min(0),points.max(0)
        xmin,ymin=np.clip(np.floor((lo[:2]+3000)/375).astype(int),0,15)
        xmax,ymax=np.clip(np.floor((hi[:2]+3000)/375).astype(int),0,15)
        prefix='c' if instance['interior']&255 in (0,13) else 'i'
        for y in range(ymin,ymax+1):
            for x in range(xmin,xmax+1):
                name=prefix+str(y*16+x)
                if name in names:assigned[name].append(instance)
    count=0
    for name in sorted(names):
        points=[];faces=[];lights=[];materials=[];v=0
        for instance in assigned[name]:
            p,f,l,m=read(definitions[instance['id']]['name'])
            points.append(p@rotation(instance).T+np.array(instance['position']));faces.append(f+v);lights.append(l);materials.append(m);v+=len(p)
        p=np.concatenate(points).astype('<f4') if points else np.empty((0,3),dtype='<f4')
        f=np.concatenate(faces).astype('<u4') if faces else np.empty((0,3),dtype='<u4')
        l=np.concatenate(lights).astype('u1') if lights else np.empty(0,dtype='u1')
        m=np.concatenate(materials).astype('u1') if materials else np.empty(0,dtype='u1')
        if len(p)>=1000000 or len(f)>=1000000:raise ValueError('SCL2 cell bound: '+name)
        data=struct.pack('<4sIII',b'SCL2',len(p),len(f),1)+p.tobytes()+f.tobytes()+l.tobytes()+bytes((-len(l))%4)+m.tobytes()
        (out/(name+'.col.bin')).write_bytes(data);count+=len(f)
    return dict(cells=len(names),triangles=count,actualLightingAndMaterialsPreserved=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--cache',type=Path,required=True);p.add_argument('--root',type=Path,required=True)
    p.add_argument('--collisions',type=Path,required=True);a=p.parse_args();print(refresh(a.cache,a.root,a.collisions))
