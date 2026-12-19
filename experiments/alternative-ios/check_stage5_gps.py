"""Tie configured GPS points to ACTIVE source building geometry and installed floors.

This is offline evidence, not a physical iPhone/door playtest. Requires numpy,
the owner's decoded IMG archives, full mobile cache and pinned engine reader.
"""
from pathlib import Path
import argparse,hashlib,importlib.util,json,re,struct
from functools import lru_cache
import numpy as np
from audit_barvikha_cache import world,archive_index
from prepare_barvikha_world import rotation,original_materials

def run(cache,decoded,engine,prepared,mode,output):
    definitions,instances=world(cache);archives=archive_index(decoded)
    spec=importlib.util.spec_from_file_location('gps_models',engine/'tools/assets/prepare_native_models.py');reader=importlib.util.module_from_spec(spec);spec.loader.exec_module(reader)
    reader.materials=lambda data,chunk:original_materials(reader,data,chunk)
    source_report=json.loads((prepared/'source-report.json').read_text())
    rejected={row['name'] for row in source_report['modelIssues'].values()}
    source=mode.read_text(encoding='utf-8');block=source.split('static gSites[][BV_SITE]={',1)[1].split('\n;',1)[0]
    rows=re.findall(r'"([^"\n]+)",(\d+),(\d+),(-?[\d.]+),(-?[\d.]+),(-?[\d.]+)',block);assert len(rows)==8
    names=['msc_admin','msk_umvd','msc_clinic','msk_busstop','msc_vokzal','msk_busstop','msk_gibdd','msk_atosalons']
    semantics=['State Duma: brvx_cum06fix facade reviewed','MVD building model; police reception chosen by us','Medical centre model and health-centre facade textures','Actual bus shelter near railway station, not skipped msc_avts terminal','Railway-station building','Our packer employment point beside the bus shelter','Traffic-police building','Active showroom building, not old empire carshop']
    @lru_cache(16)
    def triangles(number):
        data=(prepared/f'c{number}.col.bin').read_bytes();magic,nv,nf,_=struct.unpack_from('<4sIII',data);assert magic==b'SCL2'
        return np.frombuffer(data,'<f4',nv*3,16).reshape(-1,3)[np.frombuffer(data,'<u4',nf*3,16+nv*12).reshape(-1,3)]
    def hits(x,y):
        number=int(np.clip(np.floor((y+3000)/375),0,15))*16+int(np.clip(np.floor((x+3000)/375),0,15));t=triangles(number)
        a=t[:,0];u=t[:,1]-a;v=t[:,2]-a;det=u[:,0]*v[:,1]-u[:,1]*v[:,0];valid=abs(det)>1e-6;det=np.where(valid,det,1)
        dx=x-a[:,0];dy=y-a[:,1];b=(dx*v[:,1]-dy*v[:,0])/det;c=(u[:,0]*dy-u[:,1]*dx)/det;inside=valid&(b>=-1e-5)&(c>=-1e-5)&(b+c<=1.00001)
        return a[inside,2]+b[inside]*u[inside,2]+c[inside]*v[inside,2]
    results=[]
    for number,(row,name,meaning) in enumerate(zip(rows,names,semantics),1):
        label,category,org,*xyz=row;x,y,z=map(float,xyz);assert name not in rejected
        placements=[i for i in instances if definitions[i['id']]['name']==name];assert placements
        instance=min(placements,key=lambda i:sum((i['position'][k]-[x,y,z][k])**2 for k in range(2)))
        archive,offset,size=archives[name+'.dff'][-1]
        with archive.open('rb') as f:f.seek(offset);data=f.read(size)
        data=data[:12+struct.unpack_from('<I',data,4)[0]]
        children=reader.children(data,reader.first(list(reader.chunks(data,0,len(data))),16))
        frames=reader.frame_list(data,reader.first(children,14));geometries=[reader.geometry(data,c) for c in reader.children(data,reader.first(children,26)) if c[0]==15]
        parts=[]
        for atom in [c for c in children if c[0]==20]:
            info=reader.first(reader.children(data,atom),1);frame,geom,flags,_=struct.unpack_from('<4I',data,info[1])
            if flags&4:parts.append(np.array([reader.transform(p,frames,frame) for p in geometries[geom][0]]))
        points=np.concatenate(parts)@rotation(instance).T+instance['position'];low,high=points.min(0),points.max(0)
        delta=np.maximum(0,np.maximum(low[:2]-[x,y],[x,y]-high[:2]));distance=float(np.linalg.norm(delta));assert 0.1<distance<12,(name,distance)
        h=hits(x,y);ground=float(h[np.argmin(abs(h-(z-1.05)))]);assert abs(z-ground-1.05)<.01,(name,z,ground)
        assert not np.any((h>ground+.15)&(h<ground+2.05)),name
        for dx,dy in [(.7,0),(-.7,0),(0,.7),(0,-.7)]:
            q=hits(x+dx,y+dy);assert np.any(abs(q-ground)<.35) and not np.any((q>ground+.15)&(q<ground+2.05)),(name,dx,dy)
        cell=int(np.clip(np.floor((y+3000)/375),0,15))*16+int(np.clip(np.floor((x+3000)/375),0,15))
        results.append(dict(id=number,name=label,point=[x,y,z],category=int(category),organisation=int(org),model=name,meaning=meaning,activeIPL=instance['source'],sourceLine=instance['line'],origin=instance['position'],buildingBounds=[low.tolist(),high.tolist()],exteriorDistance=round(distance,3),floor=round(ground,4),headroom=2.05,footprintProbes=4,modelDFFSHA256=hashlib.sha256(data).hexdigest(),collisionFile=f'c{cell}.col.bin',collisionSHA256=hashlib.sha256((prepared/f'c{cell}.col.bin').read_bytes()).hexdigest()))
    gta=(cache/'SAMP/gta.dat').read_text(errors='replace')
    assert any(line.lstrip().startswith('#') and 'empire' in line.lower() for line in gta.splitlines())
    result=dict(status='PASS',scope='Active gta.dat -> IPL -> actual visible DFF bounds -> current prepared SCL2 floor and four probes. Facade semantics reviewed offline. Exterior approaches chosen by us; no claim of recovered original server entrances, full capsule sweep or physical iPhone acceptance.',rootCause='Previous stage2 GPS used retired empire placements from older cache-smoke; empire IPLs are commented out in complete-cache gta.dat.',placementsRead=source_report['placementsRead'],gtaDatSHA256=hashlib.sha256((cache/'SAMP/gta.dat').read_bytes()).hexdigest(),sourceSHA256=hashlib.sha256(mode.read_bytes()).hexdigest(),rejectedBusTerminal='msc_avts: missing brvx_avtos_bl01 in installed map, therefore not used as GPS destination',sites=results)
    output.parent.mkdir(parents=True,exist_ok=True);output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8');print(json.dumps(dict(status='PASS',sites=len(results),placementsRead=result['placementsRead'],sourceSHA256=result['sourceSHA256'])))

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ['cache','decoded','engine','prepared','mode','output']:p.add_argument('--'+name,type=Path,required=True)
    a=p.parse_args();run(**vars(a))
