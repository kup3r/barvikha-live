"""CPU admission evidence for actual WRL2/SCL2/SKN1/CLP1 converted resources.

This does not replace the application's Metal/runtime verifier or device play.
All source geometry, atlas layouts and matching skeletal bind vertices are read.
"""
from pathlib import Path
import argparse,hashlib,importlib.util,json,math,struct,sys
import numpy as np
from PIL import Image
from finish_barvikha_package import durations

def mesh(path,columns=16,cell=128,vehicle=False):
    data=path.read_bytes();magic,v,n,l=struct.unpack_from('<4sIII',data)
    if magic not in ([b'WRL2',b'VPC2'] if vehicle else [b'WRL2']) or not 0<v<1000000 or not 0<n<3000000 or n%3 or not 0<l<=2048:raise ValueError('WRL2 header: '+str(path))
    expected=16+v*28+n*4+(v+v%2)*2+l*2
    if len(data)!=expected:raise ValueError('WRL2 exact length: '+str(path))
    points=np.frombuffer(data,dtype='<f4',count=v*3,offset=16).reshape(v,3)
    uv=np.frombuffer(data,dtype='<f4',count=v*2,offset=16+v*12).reshape(v,2)
    idx=np.frombuffer(data,dtype='<u4',count=n,offset=16+v*20)
    layers=np.frombuffer(data,dtype='<u2',count=v,offset=16+v*24+n*4)
    if not np.isfinite(points).all() or not np.isfinite(uv).all() or abs(points).max()>=1000000 or idx.max()>=v or layers.max()>=l:raise ValueError('WRL2 attributes: '+str(path))
    image=path.with_suffix('.png')
    with Image.open(image) as im:
        im.load()
        if im.width!=columns*cell or im.height<math.ceil(l/columns)*cell or im.height>16384:raise ValueError('WRL2 actual atlas: '+str(path))
    return points,idx,l

def collision(path):
    data=path.read_bytes();magic,v,n,flags=struct.unpack_from('<4sIII',data)
    if magic!=b'SCL2' or v>=1000000 or n>=1000000 or flags!=1:raise ValueError('SCL2 header')
    expected=16+v*12+n*12+((n+3)//4)*4+n
    if len(data)!=expected:raise ValueError('SCL2 length')
    points=np.frombuffer(data,dtype='<f4',count=v*3,offset=16)
    idx=np.frombuffer(data,dtype='<u4',count=n*3,offset=16+v*12)
    if not np.isfinite(points).all() or (len(idx) and idx.max()>=v):raise ValueError('SCL2 coordinates/indices')
    return n

def bind_pose(path,expected):
    data=path.read_bytes();magic,v,n,b=struct.unpack_from('<4sIII',data)
    if magic!=b'SKN1' or v!=len(expected) or len(data)!=144+n*72+b*68+v*32:raise ValueError('SKN1 layout')
    def matrix(at):return np.frombuffer(data,dtype='<f4',count=16,offset=at).reshape(4,4).T.astype('f8')
    basis=matrix(80)@matrix(16);globals=[];at=144;tags=set()
    for k in range(n):
        parent,bone=struct.unpack_from('<ii',data,at)
        if not -1<=parent<k or bone < -1 or (bone>=0 and bone in tags):raise ValueError('SKN1 frame hierarchy')
        if bone>=0:tags.add(bone)
        local=matrix(at+8);globals.append(local if parent<0 else globals[parent]@local);at+=72
    palette=[]
    for _ in range(b):
        frame=struct.unpack_from('<I',data,at)[0]
        if frame>=n:raise ValueError('SKN1 bone frame')
        palette.append(basis@globals[frame]@matrix(at+4));at+=68
    raw=np.frombuffer(data,dtype='u1',offset=at).reshape(v,32)
    points=np.ascontiguousarray(raw[:,:12]).view('<f4').reshape(v,3)
    ids=raw[:,12:16];weights=np.ascontiguousarray(raw[:,16:]).view('<f4').reshape(v,4)
    if ids.max()>=b or weights.min()<0 or abs(weights.sum(1)-1).max()>=.01:raise ValueError('SKN1 vertex weights')
    homogeneous=np.concatenate([points,np.ones((v,1))],axis=1)
    transformed=np.einsum('vbij,vj,vb->vi',np.array(palette)[ids],homogeneous,weights,optimize=True)
    error=float(np.linalg.norm(transformed[:,:3]-expected,axis=1).max())
    if not math.isfinite(error) or error>=.005:raise ValueError('SKN1 bind vertices disagree: '+str(error))
    return error

def rig(path,base_points):
    doc=json.loads(path.read_text());nodes=doc['nodes'];globals=[]
    if doc['version'] not in [1,2]:raise ValueError('Unexpected generated vehicle rig encoding')
    base=path.with_suffix('')
    for key,suffix in [('binarySHA256','.bin'),('atlasSHA256','.png'),('normalsSHA256','.normals.bin')]:
        actual=hashlib.sha256(Path(str(base)+suffix).read_bytes()).hexdigest()
        if doc.get(key)!=actual:raise ValueError('Vehicle family hash mismatch: '+key)
    for k,node in enumerate(nodes):
        if not -1<=node['parent']<k:raise ValueError('Rig hierarchy')
        local=np.array(node['matrix']).reshape(4,4).T
        globals.append(local if node['parent']<0 else globals[node['parent']]@local)
    points,idx,_=mesh(path.with_suffix('.bin'),8,vehicle=True)
    if len(base_points)!=len(points):raise ValueError('Vehicle raw/static family count')
    expected=base_points[:,[0,2,1]]*np.array([1,-1,1])
    worst=0
    for draw in doc['draws']:
        start,count,node=draw['start'],draw['count'],draw['node']
        if node>=len(nodes) or start<0 or count<0 or start+count>len(idx) or start%3 or count%3:raise ValueError('Rig draw')
        vertices=np.unique(idx[start:start+count]);homogeneous=np.concatenate([points[vertices],np.ones((len(vertices),1))],axis=1)
        posed=homogeneous@globals[node].T
        error=float(np.linalg.norm(posed[:,:3]-expected[vertices],axis=1).max()) if len(vertices) else 0
        worst=max(worst,error)
    if not math.isfinite(worst) or worst>.005:raise ValueError('Vehicle rest geometry differs: '+str(worst))
    return worst

def validate(root,zgta):
    spec=importlib.util.spec_from_file_location('upstream_package',zgta/'tools/assets/prepare_native_resource_package.py')
    upstream=importlib.util.module_from_spec(spec);spec.loader.exec_module(upstream)
    game=root/'game';world=json.loads((game/'world/index.json').read_text());report=dict(worldCells=0,worldTriangles=0,collisionTriangles=0,pedestrianBindErrors={},vehicleRestErrors={},scope='CPU formats, actual images, skeleton bind association and vehicle rest geometry; no Metal upload or iPhone input test')
    if world['sourceProfile']!='barvikha-mobile-v16' or world['bootstrapCell']!=136:raise ValueError('Wrong world profile')
    for prefix,rows in [('c',world['detail']['cells']),('i',world['inside']['cells'])]:
        for row in rows:
            base=game/'world'/(prefix+str(row['cell']))
            points,idx,layers=mesh(base.with_suffix('.bin'))
            if len(idx)!=row['triangles']*3 or layers!=row['layers']:raise ValueError('World index/file disagreement')
            report['collisionTriangles']+=collision(Path(str(base)+'.col.bin'))
            report['worldTriangles']+=len(idx)//3;report['worldCells']+=1
    library=game/'native/models/animations.clips.bin'
    if not upstream.valid_skeletal_library(library):raise ValueError('Native CLP1 structure rejected')
    clips=durations(library);report['animationNames']=len(clips)
    index=json.loads((game/'native/models/index.json').read_text())
    for kind,rows in index.items():
        for ident,name in rows.items():
            base=game/'native/models'/name;points,idx,layers=mesh(base.with_suffix('.bin'),8)
            if kind=='peds':
                skeleton=Path(str(base)+'.skel.bin')
                if not upstream.valid_skeletal_pair(skeleton,base.with_suffix('.bin')):raise ValueError('Native SKN1 structure rejected')
                report['pedestrianBindErrors'][name]=bind_pose(skeleton,points)
            elif kind=='vehicles':report['vehicleRestErrors'][name]=rig(Path(str(base)+'.rig.json'),points)
    riders=json.loads((game/'native/riders.json').read_text())['models']
    for row in riders.values():
        if not all(clips.get(c,0)>0 for c in row['clips'].values()):raise ValueError('Rider clip missing')
        if 'group' not in row:raise ValueError('No boarding association')
    source=json.loads((game/'world/source-report.json').read_text())
    report.update(status='PASS',sourceModelIssues=len(source['modelIssues']),missingSourceTextures=source['missingTextures'],farLOD=False)
    from serve_prepared_cache import catalog
    manifest,_,_=catalog(root)
    report['verifiedContentID']=manifest['contentID'];report['requiredFiles']=len(manifest['resources'])
    report['requiredBytes']=sum(r['bytes'] for r in manifest['resources'])
    write=root/'cpu-validation.json';write.write_text(json.dumps(report,indent=2)+'\n')
    return report

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--zgta',type=Path,required=True);a=p.parse_args()
    print(json.dumps(validate(a.root,a.zgta),indent=2))
