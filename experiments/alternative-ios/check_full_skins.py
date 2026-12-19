"""Exercise every staged skin with unchanged native pose/animation code.

One process per model bounds memory and records a failing model instead of
silently admitting it. Metal allocation alone is inert, as in check_mobile_core.
This is CPU admission, not a physical iPhone or GPU certificate.
"""
from pathlib import Path
import argparse, hashlib, json, shutil, subprocess
from check_mobile_core import method


def run(engine, stage, output):
    output.mkdir(parents=True, exist_ok=True)
    sources=[]
    names=['NativeActorAnimation','NativeSkeletalActor','NativeGunAnimation','NativeSwimAnimation',
           'NativeFlightAnimation','NativeFootAnimation','NativeRiderAnimation','NativeGameInput',
           'NativeGameCamera','ServerAddress']
    for name in names:
        path=output/(name+'.swift')
        path.write_text((engine/'ios/App'/(name+'.swift')).read_text().replace('import Metal\n',''))
        sources.append(str(path))
    renderer=(engine/'ios/App/NativeWorldRenderer.swift').read_text()
    adapter='''import Foundation
import simd
struct MTLResourceOptions {static let storageModeShared=Self()}
final class MTLBuffer {}
final class MTLDevice {func makeBuffer<T>(bytes:T,length:Int,options:MTLResourceOptions)->MTLBuffer? {MTLBuffer()}}
final class MTLRenderCommandEncoder {
 func setVertexBuffer(_ b:MTLBuffer?,offset:Int,index:Int){}
 func setVertexBytes(_ p:UnsafeRawPointer,length:Int,index:Int){}
}
final class CameraOwner {
 let gameCamera=NativeGameCamera(persistViews:false)
 var driving=false,heading:Float=1.2,cameraPitch:Float=0,actorHeading:Float=1.2
 var acceptsMouseLook:Bool {true};var acceptsFootMouseLook:Bool {!driving}
 struct Preferences {var cameraSensitivity=1.0,invertY=false}
 let appPreferences=Preferences()
'''+method(renderer,'    func dragMobileLook(')+'\n'+method(renderer,'    func dragFootLook(')+'\n}\n'
    path=output/'GPUAdapter.swift';path.write_text(adapter);sources.append(str(path))
    here=Path(__file__).resolve().parent
    text=(here/'check_mobile_core.swift').read_text()
    text=text.replace('let names=Set((index["peds"] as! [String:String]).values)',
                      'let names:Set<String>=[CommandLine.arguments[3]]')
    main=output/'main.swift';main.write_text(text);sources.append(str(main))
    exe=(output/'check-skin').resolve()
    subprocess.run(['xcrun','swiftc','-j','2','-swift-version','5','-O',*sources,'-o',str(exe)],check=True)
    actors=json.loads((stage/'full-actor-report.json').read_text())
    poses=json.loads((stage/'full-skin-pose-report.json').read_text())
    result=dict(scope='Real native Swift idle/walk/run pose and floor tests; inert Metal allocation, no iPhone or GPU test',
                accepted=[],rejected=[],sourceSkins=actors['sourceSkins'])
    for row in actors['skins']:
        name=row['model'];evidence=output/(str(row['id'])+'.json')
        if name not in poses['models']:
            result['rejected'].append(dict(id=row['id'],model=name,reason='Source upright idle pose failed'))
            continue
        process=subprocess.run([str(exe),str(stage),str(evidence),name],capture_output=True,text=True)
        (output/(str(row['id'])+'.log')).write_text(process.stdout+process.stderr)
        if process.returncode:
            result['rejected'].append(dict(id=row['id'],model=name,reason='Native pose/floor admission failed',returnCode=process.returncode))
        else:
            assert json.loads(evidence.read_text())['status']=='PASS'
            result['accepted'].append(dict(id=row['id'],model=name,skeletonSHA256=hashlib.sha256((stage/'game/native/models'/(name+'.skel.bin')).read_bytes()).hexdigest()))
        (output/'full-skins-validation.json').write_text(json.dumps(result,indent=2)+'\n')
        print('Skins:',len(result['accepted']),'accepted,',len(result['rejected']),'rejected',flush=True)
    for row in actors['errors']:
        if row['kind']=='peds':result['rejected'].append(dict(id=row['id'],model=row['model'],reason=row['error']))
    assert len(result['accepted'])+len(result['rejected'])==result['sourceSkins']
    result['status']='PASS_WITH_EXPLICIT_EXCLUSIONS' if result['rejected'] else 'PASS'
    (output/'full-skins-validation.json').write_text(json.dumps(result,indent=2)+'\n')


if __name__=='__main__':
    p=argparse.ArgumentParser()
    for key in ['engine','stage','output']:p.add_argument('--'+key,type=Path,required=True)
    a=p.parse_args();run(a.engine,a.stage,a.output)
