"""Execute real native pose/camera math with our cache; no GPU claim.

The Metal allocation/encoder adapter alone is inert. Skin decoding, palette,
original animation accumulation and camera algorithms are unchanged Swift.
"""
from pathlib import Path
import argparse,hashlib,json,shutil,subprocess,tempfile,urllib.request,zipfile

def method(text,marker):
    a=text.index(marker);b=text.index('{',a)+1;depth=1
    while depth:depth+=(text[b]=='{')-(text[b]=='}');b+=1
    return text[a:b].replace('private ','')

def main(engine,output):
    output.mkdir(parents=True,exist_ok=True);here=Path(__file__).resolve().parent
    spec=json.loads((here/'public-cache.json').read_text())
    archive=output/'cache.zip'
    if not archive.exists():urllib.request.urlretrieve(spec['url'],archive)
    with archive.open('rb') as f:assert hashlib.file_digest(f,'sha256').hexdigest()==spec['sha256']
    fixture=output/'fixture';fixture.mkdir(exist_ok=True)
    wanted=['game/native/models/animations.clips.bin','game/native/models/index.json','game/world/peds.json']
    with zipfile.ZipFile(archive) as z:
        manifest=json.loads(z.read('zgta-resources.json'));rows={r['path']:r for r in manifest['resources']}
        models=json.loads(z.read('blobs/'+rows[wanted[1]]['sha256']))['peds']
        wanted+=['game/native/models/'+name+'.skel.bin' for name in set(models.values())]
        for name in wanted:
            row=rows[name];data=z.read('blobs/'+row['sha256'])
            assert len(data)==row['bytes'] and hashlib.sha256(data).hexdigest()==row['sha256']
            path=fixture/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)
    names=['NativeActorAnimation','NativeSkeletalActor','NativeGunAnimation','NativeSwimAnimation','NativeFlightAnimation','NativeFootAnimation','NativeRiderAnimation','NativeGameInput','NativeGameCamera','ServerAddress']
    renderer=(engine/'ios/App/NativeWorldRenderer.swift').read_text()
    stubs='''import Foundation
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
    with tempfile.TemporaryDirectory(dir=output) as folder:
        folder=Path(folder);sources=[]
        for name in names:
            source=(engine/'ios/App'/(name+'.swift')).read_text().replace('import Metal\n','')
            path=folder/(name+'.swift');path.write_text(source);sources.append(str(path))
        (folder/'GPUAdapter.swift').write_text(stubs)
        shutil.copy2(here/'check_mobile_core.swift',folder/'main.swift')
        exe=folder/'check'
        subprocess.run(['xcrun','swiftc','-j','2','-swift-version','5','-O','-module-cache-path',str(output/'modules'),
                        *sources,str(folder/'GPUAdapter.swift'),str(folder/'main.swift'),'-o',str(exe)],check=True)
        subprocess.run([str(exe),str(fixture),str(output/'mobile-core-validation.json')],check=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();main(a.engine,a.output)
