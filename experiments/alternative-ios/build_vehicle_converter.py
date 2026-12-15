"""Compile the real upstream CPU decoders and our source-native vehicle exporter."""
from pathlib import Path
import argparse,shutil,subprocess

p=argparse.ArgumentParser();p.add_argument('candidate',type=Path);p.add_argument('build',type=Path);a=p.parse_args()
names=['NativeRenderWareDFF','NativeRenderWareTXD','NativeRenderWareCollision','NativeRenderWareModel',
       'NativeRenderWareVehicle','NativeOriginalCarPhysics','NativeVehicleRig','NativeVehiclePaint','NativeInstalledVehicleRig',
       'NativeRiderAnimation','NativeInstalledCarRider']
a.build.mkdir(parents=True,exist_ok=True);sources=[]
for name in names:
    text=(a.candidate/'ios/App'/(name+'.swift')).read_text()
    if name in ['NativeVehicleRig','NativeVehiclePaint','NativeRiderAnimation']:
        # The same bounded data records can also be emitted by this converter.
        text=text.replace(':Decodable',':Codable').replace(': Decodable',': Codable')
    if name=='NativeInstalledVehicleRig':text=text.replace('    private let bindings: [Binding?]','    let exportBindings: [Binding?]\n    private var bindings:[Binding?] { exportBindings }').replace('        bindings = bound','        exportBindings = bound').replace('            bindings = parts.bindings','            exportBindings = parts.bindings')
    target=a.build/(name+'.swift');target.write_text(text);sources.append(str(target))
library=(a.candidate/'ios/App/NativeSkeletalActor.swift').read_text().split('struct NativeSkinVertex {',1)[0].replace('import Metal\n','')
target=a.build/'NativeSkeletalAnimationLibrary.swift';target.write_text(library);sources.append(str(target))
handling=a.build/'NativeOriginalVehicleHandling.swift';shutil.copy2(a.candidate/'native-installer/swift'/handling.name,handling);sources.append(str(handling))
helper=Path(__file__).with_name('NativeBarvikhaVehicleExport.swift');sources.append(str(helper))
main=a.build/'main.swift';main.write_text('''import Foundation
do {
    guard CommandLine.arguments.count==3 else { exit(64) }
    try NativeBarvikhaVehicleExport.export(game:URL(fileURLWithPath:CommandLine.arguments[1]),inputs:URL(fileURLWithPath:CommandLine.arguments[2]))
} catch { fputs("Vehicle conversion failed: \\(error)\\n",stderr);exit(1) }
''');sources.append(str(main))
subprocess.run(['xcrun','swiftc','-Onone','-j','1','-whole-module-optimization','-num-threads','1',*sources,'-o',str(a.build/'barvikha-vehicle-converter')],check=True)
