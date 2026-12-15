"""Materialize each SKN1's true weighted stored pose into its WRL2 companion.

Custom Barvikha DFF frame hierarchies need not be stored in their inverse-bind
pose. Their actual mesh, texture coordinates, weights, bones and animations are
preserved. The static companion must match what those same bones produce; it
must not pretend the raw atomic transform is the weighted skeletal pose.
"""
from pathlib import Path
import argparse,hashlib,importlib.util,json,struct,sys
import numpy as np

def prepare(root,zgta,names=None,source_clips=None):
    game=root/'game';models=game/'native/models';index=json.loads((models/'index.json').read_text())['peds'];report={}
    sys.path.insert(0,str(zgta.resolve()))
    from tools.assets import prepare_native_animations as animation
    clips=source_clips or animation.clips_from_anp3(game/'world/pedanims.bin',('idle_stance','car_sit','car_getin_lhs','car_getout_lhs'))
    metadata=json.loads((models/'pedestrians.json').read_text())
    for name in (index.values() if names is None else names):
        source=models/(name+'.skel.bin');data=source.read_bytes();magic,v,n,b=struct.unpack_from('<4sIII',data)
        if magic!=b'SKN1' or len(data)!=144+n*72+b*68+v*32:raise ValueError('Unexpected SKN1 layout')
        matrix=lambda at:np.frombuffer(data,dtype='<f4',count=16,offset=at).reshape(4,4).T.astype('f8')
        basis=matrix(80)@matrix(16);globals=[];at=144
        for k in range(n):
            parent=struct.unpack_from('<i',data,at)[0]
            if not -1<=parent<k:raise ValueError('Non-topological skeleton')
            local=matrix(at+8);globals.append(local if parent<0 else globals[parent]@local);at+=72
        palette=[]
        for _ in range(b):
            frame=struct.unpack_from('<I',data,at)[0];palette.append(basis@globals[frame]@matrix(at+4));at+=68
        raw=np.frombuffer(data,dtype='u1',offset=at).reshape(v,32)
        positions=np.ascontiguousarray(raw[:,:12]).view('<f4').reshape(v,3)
        ids=raw[:,12:16];weights=np.ascontiguousarray(raw[:,16:]).view('<f4').reshape(v,4)
        homogeneous=np.concatenate([positions,np.ones((v,1))],axis=1)
        bind=np.einsum('vbij,vj,vb->vi',np.array(palette)[ids],homogeneous,weights,optimize=True)[:,:3].astype('<f4')
        mesh=models/(name+'.bin');body=bytearray(mesh.read_bytes())
        if struct.unpack_from('<I',body,4)[0]!=v or not np.isfinite(bind).all():raise ValueError('Skeletal family disagreement')
        before=np.frombuffer(body,dtype='<f4',count=v*3,offset=16).reshape(v,3).copy()
        error=float(np.linalg.norm(before-bind,axis=1).max())
        body[16:16+v*12]=bind.tobytes();mesh.write_bytes(body)
        # Anchors follow the same original-pose route as NativeSkeletalActor,
        # with the ANP3 root track and its real source bone translations.
        frames,bones,nodes,atomic,points,order,indices,influences,inverse,floor=animation.pedestrian_data(game/(name+'.dff'))
        def pose(clip,time):
            tracks=clips[clip][1];world=[]
            for k,(values,parent) in enumerate(frames):
                local=animation.mat(values);bone=next((bone for bone,frame in bones.items() if frame==k),None)
                if bone in tracks:
                    keys=tracks[bone]
                    place=animation.sample_translation(keys,time) if any(key[2] is not None for key in keys) else values[9:12]
                    if bone==0:place=tuple(values[9+j]+place[j] for j in range(3))
                    local=animation.quat_mat(animation.sample(keys,time),place)
                world.append(animation.multiply(world[parent],local) if parent>=0 else local)
            lift=(1,0,0,0,0,1,0,0,0,0,1,1,0,0,0,1)
            return [animation.multiply(lift,value) for value in world]
        samples={'standing':('idle_stance',0),'car_sit':('car_sit',0),'entryStart':('car_getin_lhs',0),
            'entryEnd':('car_getin_lhs',clips['car_getin_lhs'][0]),'exitStart':('car_getout_lhs',0),
            'exitEnd':('car_getout_lhs',clips['car_getout_lhs'][0])}
        row={label:list(animation.apply(pose(clip,time)[bones[1]],(0,0,0))) for label,(clip,time) in samples.items()}
        world=pose('idle_stance',0)
        idle_palette=np.array([animation.multiply(world[bones[bone]],inverse[index]) for bone,index,_ in nodes]).reshape(-1,4,4)
        idle=np.einsum('vbij,vj,vb->vi',idle_palette[ids],homogeneous,weights,optimize=True)[:,:3]
        height=float(np.ptp(idle,axis=0)[2]);width=float(np.ptp(idle,axis=0)[0])
        head=animation.apply(world[bones[5]],(0,0,0));hip=animation.apply(world[bones[1]],(0,0,0))
        # Wide authored costumes are not horizontal bodies. Use their real
        # head/pelvis vertical ordering, rather than rejecting broad silhouettes.
        if not 1.2<height<2.5 or head[2]-hip[2]<=0.1:
            raise ValueError('Original animated pedestrian is not upright: '+name+' height='+str(height)+' width='+str(width))
        row['height']=height;metadata[name]=row
        report[name]=dict(maximumRawAtomicBindDifference=error,storedPoseMaterialized=True,
            uprightIdleHeight=height,uprightIdleWidth=width,headAbovePelvis=head[2]-hip[2],meshSHA256=hashlib.sha256(body).hexdigest(),
            skeletonSHA256=hashlib.sha256(data).hexdigest(),sourceWeightsAndAnimationPreserved=True)
    (models/'pedestrians.json').write_text(json.dumps(metadata,separators=(',',':')))
    (root/'skeletal-adaptation.json').write_text(json.dumps(report,indent=2)+'\n')
    return report

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--zgta',type=Path,required=True);a=p.parse_args()
    print(json.dumps(prepare(a.root,a.zgta),indent=2))
