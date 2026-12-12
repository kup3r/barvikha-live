"""Fast Apple SDK syntax check before the full Swift/dependency build."""
from pathlib import Path
import subprocess

root=Path(__file__).resolve().parent
for sdk,target in [('iphonesimulator','x86_64-apple-ios16.0-simulator'),('iphoneos','arm64-apple-ios16.0')]:
    sdk_path=subprocess.check_output(['xcrun','--sdk',sdk,'--show-sdk-path'],text=True).strip()
    for name in ['NativeHUDOverlay.mm','NativePauseRenderer.mm','NativeGameBridge.mm']:
        print('Checking',target,name,flush=True)
        command=['xcrun','--sdk',sdk,'clang++','-fsyntax-only','-fobjc-arc','-std=c++17','-fno-color-diagnostics','-Wno-deprecated-declarations','-isysroot',sdk_path,'-target',target,str(root/'Sources'/name)]
        result=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        print(result.stdout,flush=True)
        if result.returncode:raise SystemExit(result.returncode)
print('PASS native interop syntax: iPhone arm64 and simulator x86_64')
