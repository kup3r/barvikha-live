"""Reproduce missing classes and verify corrected authored cell in real Rapier."""
from pathlib import Path
import argparse,hashlib,json,platform,shutil,subprocess,zipfile,urllib.request

def main(engine,output):
    here=Path(__file__).resolve().parent;output.mkdir(parents=True,exist_ok=True)
    spec=json.loads((here/'public-cache.json').read_bytes());archive=output/'cache.zip'
    urllib.request.urlretrieve(spec['url'],archive)
    with archive.open('rb') as f:assert hashlib.file_digest(f,'sha256').hexdigest()==spec['sha256']
    fixture=output/'fixture'
    with zipfile.ZipFile(archive) as z:
        manifest=json.loads(z.read('zgta-resources.json'));rows={r['path']:r for r in manifest['resources']}
        for name in ['game/native/vehicles.physics.json','game/world/c136.col.bin']:
            r=rows[name];data=z.read('blobs/'+r['sha256']);assert len(data)==r['bytes'] and hashlib.sha256(data).hexdigest()==r['sha256']
            target=fixture/name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
    library=engine/'local-only/native-physics'/('macos-arm64' if platform.machine()=='arm64' else 'macos-x86_64')
    subprocess.run(['python3',str(engine/'native-physics/source_stamp.py'),'check',str(library)],check=True)
    names=['ServerAddress','WorldCollision','NativeWorldRay','SwiftRapierWorld','NativeGroundVehicle','NativeOtherVehicles',
           'NativeUnattendedVehicle','NativeVehicleDamage','NativeVehicleDamageController','NativeVehicleDynamics',
           'NativeVehicleForces','NativeBikeDynamics','NativeFlightDynamics','NativeVehicleBuoyancy','NativeTrainDynamics','NativeVehicleCoupling']
    shutil.copy2(here/'check_barvikha_physics.swift',output/'main.swift')
    command=['xcrun','swiftc','-j','1','-whole-module-optimization','-num-threads','1','-Onone','-module-cache-path',str(output/'modules'),
        '-I',str(engine/'native-physics/include'),*[str(engine/'ios/App'/(name+'.swift')) for name in names],
        str(output/'main.swift'),'-L',str(library),'-lzgtasa_native_physics','-framework','Security','-framework','CoreFoundation','-o',str(output/'check')]
    subprocess.run(command,check=True)
    subprocess.run([str(output/'check'),str(fixture),str(output/'physical-cell-validation.json')],check=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();main(a.engine.resolve(),a.output.resolve())
