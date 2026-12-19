"""Validate our actual configured points against installed SCL2 collision cells."""
from pathlib import Path
from functools import lru_cache
import argparse,hashlib,json,re,struct
import numpy as np

def run(world:Path,pawn:Path,report:Path):
    @lru_cache(32)
    def triangles(key):
        path=world/(key+'.col.bin');data=path.read_bytes();magic,nv,nf,_=struct.unpack_from('<4sIII',data)
        assert magic==b'SCL2' and nv<1_000_000 and nf<1_000_000
        v=np.frombuffer(data,'<f4',nv*3,16).reshape(-1,3);f=np.frombuffer(data,'<u4',nf*3,16+nv*12).reshape(-1,3)
        assert np.isfinite(v).all() and int(f.max())<len(v)
        return v[f],path
    def floor(x,y,interior,maxz):
        cell=int(np.clip(np.floor((y+3000)/375),0,15))*16+int(np.clip(np.floor((x+3000)/375),0,15))
        tri,path=triangles(('i' if interior not in (0,13) else 'c')+str(cell))
        a=tri[:,0];v0=tri[:,1]-a;v1=tri[:,2]-a;den=v0[:,0]*v1[:,1]-v0[:,1]*v1[:,0];valid=np.abs(den)>0.001;den=np.where(valid,den,1)
        dx=x-a[:,0];dy=y-a[:,1];u=(dx*v1[:,1]-dy*v1[:,0])/den;v=(v0[:,0]*dy-v0[:,1]*dx)/den
        inside=valid&(u>=-0.0001)&(v>=-0.0001)&(u+v<=1.0001);heights=a[:,2]+u*v0[:,2]+v*v1[:,2];hits=heights[inside]
        possible=hits[(hits<=maxz)&(hits>=maxz-12)]
        for z in sorted(set(round(float(t),3) for t in possible),reverse=True):
            if not np.any((hits>z+.15)&(hits<z+2)):return z,path
        return None,path
    table=pawn.read_text(encoding='utf-8').split('static const gSites[][BV_SITE]=',1)[1].split(';',1)[0];rows=[]
    for ident,match in enumerate(re.finditer(r'\{\s*"([^"]+)",([^}]+)\}',table,re.S),1):
        v=[float(s.strip()) for s in match.group(2).strip().split(',')];assert len(v)==9
        points=[('exterior',v[2:5],0)]+([('interior',v[5:8],int(v[8]))] if v[1]>0 else [])
        for kind,point,interior in points:
            z,path=floor(point[0],point[1],interior,point[2]-.8);assert z is not None and abs(point[2]-1.05-z)<.03,(ident,point,z)
            probes=[floor(point[0]+dx,point[1]+dy,interior,z+1)[0] for dx,dy in [(.7,0),(-.7,0),(0,.7),(0,-.7)]]
            assert all(t is not None and abs(t-z)<.5 for t in probes),(ident,probes)
            rows.append(dict(id=ident,name=match.group(1),kind=kind,position=point,interior=interior,floorZ=z,footprintFloorHeights=probes,collisionFile=path.name,collisionSHA256=hashlib.sha256(path.read_bytes()).hexdigest()))
    assert len(rows)==11
    result=dict(status='PASS',checks=len(rows),scope='Actual SCL2 floor ray intersections, point headroom and four nearby floor probes. Not full capsule movement, doorway/signage or physical iPhone acceptance.',sourceSHA256=hashlib.sha256(pawn.read_bytes()).hexdigest(),points=rows,railwayStationIdentified=False,busLocationMeaning='Our chosen transport spawn near empe_avt compound; semantic inference, not recovered original server spawn',disabledInteriors=['barracks: no suitable collision floor found'])
    report.parent.mkdir(parents=True,exist_ok=True);report.write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8');print('PASS: 11 configured floor points and nearby probes')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--world',type=Path,required=True);p.add_argument('--pawn',type=Path,required=True);p.add_argument('--report',type=Path,required=True);a=p.parse_args();run(a.world,a.pawn,a.report)
