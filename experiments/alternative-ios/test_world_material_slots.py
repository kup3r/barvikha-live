import argparse, importlib.util, struct
from pathlib import Path
from unittest.mock import patch
import numpy as np
from PIL import Image
import prepare_barvikha_world as world

def chunk(kind,body):
    return struct.pack('<III',kind,len(body),0x1803ffff)+body

def material(name,rgba):
    return chunk(7,chunk(1,b'\0'*4+rgba)+chunk(6,chunk(2,name.encode('ascii')+b'\0')))

def material_list(refs,*items):
    return chunk(8,chunk(1,struct.pack(f'<I{len(refs)}i',len(refs),*refs))+b''.join(items))

def run(reader):
    wall=material('Wall',b'\xe0\xe1\xe2\xff');roof=material('Roof',b'\xe3\xe4\xe5\xff')
    def read(payload):
        return world.original_materials(reader,payload,next(reader.chunks(payload,0,len(payload))))
    unique=read(material_list([-1,-1],wall,roof))
    assert [name for _,name in unique]==['wall','roof']
    assert read(material_list([]))==[]
    assert read(material_list([-1,0,-1,1],wall,roof))==[unique[0],unique[0],unique[1],unique[0]]
    for payload in [material_list([1,-1],wall),material_list([-1,-2],wall),material_list([-1,-1],wall),material_list([],wall),chunk(8,chunk(1,struct.pack('<I',2))),chunk(8,wall)]:
        try:read(payload)
        except ValueError:pass
        else:raise AssertionError('accepted malformed slots')
    materials=read(material_list([-1,0,-1],wall,roof))
    points=np.array([[0,0,0],[1,0,0],[0,1,0]],dtype='<f4');uv=np.array([[0,0],[1,0],[0,1]],dtype='<f4');index=np.arange(3,dtype='<u4')
    parts=[(points,uv,index,np.tile(np.frombuffer(rgba,dtype='u1'),(3,1)),name) for rgba,name in materials]
    named=['','roof','wall'];colours={'roof.png':(21,119,211,255),'wall.png':(204,31,59,255)}
    assets={name:{'png':name+'.png'} for name in named if name};capture={}
    with patch.object(Path,'write_bytes',lambda path,blob:capture.update(mesh=blob)), patch.object(Image,'open',lambda path:Image.new('RGBA',(1,1),colours[path.name])), patch.object(Image.Image,'save',lambda image,path,**kw:capture.update(atlas=image.copy())):
        world.write_mesh(Path('c136.bin'),parts,named,128,assets,Path('synthetic'))
    mesh=capture['mesh']
    assert struct.unpack_from('<4sIII',mesh)==(b'WRL2',9,9,3)
    assert struct.unpack_from('<9H',mesh,16+9*(12+8+4+4))==(2,2,2,2,2,2,1,1,1)
    assert capture['atlas'].getpixel((129,1))==colours['roof.png']
    assert capture['atlas'].getpixel((257,1))==colours['wall.png']
    print('PASS: material aliases, malformed slots and WRL2 colour atlas/layers')

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--zgta',required=True,type=Path)
    spec=importlib.util.spec_from_file_location('pinned_zgta',parser.parse_args().zgta/'tools/assets/prepare_native_models.py')
    reader=importlib.util.module_from_spec(spec);spec.loader.exec_module(reader)
    run(reader)
