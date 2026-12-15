"""Render the real UIKit pause/settings/loading on an iPhone simulator.

The profile is a labeled UI fixture, not evidence of real server gameplay.
"""
from pathlib import Path
import argparse,json,plistlib,shutil,subprocess,time

def run(engine,output):
    output=output.resolve();output.mkdir(parents=True,exist_ok=True)
    source=output/'App';source.mkdir(exist_ok=True);here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaInterface.swift',source/'NativeBarvikhaInterface.swift')
    shutil.copy2(engine/'ios/App/NativeAppSettings.swift',source/'NativeAppSettings.swift')
    art=source/'BarvikhaArt';shutil.copytree(here.parent/'embedded-launcher/Resources/HUD',art,dirs_exist_ok=True)
    shutil.copy2(here.parent/'embedded-launcher/Resources/engine_loading.png',art/'engine_loading.png')
    shutil.copytree(here.parents[1]/'ios/Resources/Fonts',source/'Fonts',dirs_exist_ok=True)
    (source/'App.swift').write_text('''import UIKit
@main final class PreviewDelegate:UIResponder,UIApplicationDelegate {
 var window:UIWindow?
 func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?)->Bool {
  let screen=CommandLine.arguments.first(where:{$0.hasPrefix("--screen=")})?.split(separator:"=").last.map(String.init) ?? "pause"
  let controller:UIViewController
  if screen=="settings" {controller=NativeBarvikhaOptionsController(settings:.shared)}
  else if screen=="loading" {
   controller=UIViewController();controller.loadViewIfNeeded()
   let loading=BarvikhaEngineLoadingView(frame:controller.view.bounds);loading.autoresizingMask=[.flexibleWidth,.flexibleHeight]
   controller.view.addSubview(loading);loading.update(completed:4,total:6,connected:true,failure:nil)
  } else {controller=NativeBarvikhaPauseController(profile:.init(nickname:"Kuper_Test",id:"0",cash:"0",health:100,armour:0))}
  let window=UIWindow(frame:UIScreen.main.bounds);window.rootViewController=controller;window.makeKeyAndVisible();self.window=window;return true
 }
}
''')
    info=dict(CFBundleDisplayName='Barvikha UI preview',CFBundleIdentifier='com.barvikha.interface.preview',CFBundleVersion='1',
        CFBundleShortVersionString='1.0',CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleName='$(PRODUCT_NAME)',
        CFBundlePackageType='APPL',LSRequiresIPhoneOS=True,UIStatusBarHidden=True,UIViewControllerBasedStatusBarAppearance=False,
        UILaunchScreen={},UISupportedInterfaceOrientations=['UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'],
        UIAppFonts=['ttnorms_bold.ttf','ttnorms_extralight.ttf','ttnorms_bolditalic.ttf','ttnorms_blackitalic.ttf'])
    (source/'Info.plist').write_bytes(plistlib.dumps(info))
    (output/'project.yml').write_text('''name: BarvikhaPreview
options:
  deploymentTarget:
    iOS: '16.0'
targets:
  BarvikhaPreview:
    type: application
    platform: iOS
    sources: [App]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.barvikha.interface.preview
        INFOPLIST_FILE: App/Info.plist
        SWIFT_VERSION: '5.0'
        TARGETED_DEVICE_FAMILY: '1'
        CODE_SIGNING_ALLOWED: 'NO'
''')
    subprocess.run(['xcodegen','generate','--spec',str(output/'project.yml')],check=True)
    with (output/'build.log').open('w') as log:
        subprocess.run(['xcodebuild','-project',str(output/'BarvikhaPreview.xcodeproj'),'-scheme','BarvikhaPreview','-sdk','iphonesimulator',
            '-configuration','Debug','-derivedDataPath',str(output/'build'),'CODE_SIGNING_ALLOWED=NO','build'],stdout=log,stderr=subprocess.STDOUT,check=True)
    runtimes=json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','--json']))['runtimes']
    choices=[r for r in runtimes if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')]
    runtime=max(choices,key=lambda r:tuple(map(int,r['version'].split('.'))))
    device=subprocess.check_output(['xcrun','simctl','create','Barvikha interface review','com.apple.CoreSimulator.SimDeviceType.iPhone-13',runtime['identifier']],text=True).strip()
    subprocess.run(['xcrun','simctl','boot',device],check=True);subprocess.run(['xcrun','simctl','bootstatus',device,'-b'],check=True)
    subprocess.run(['xcrun','simctl','install',device,str(output/'build/Build/Products/Debug-iphonesimulator/BarvikhaPreview.app')],check=True)
    for screen in ['pause','settings','loading']:
        subprocess.run(['xcrun','simctl','launch',device,'com.barvikha.interface.preview','--screen='+screen],check=True)
        time.sleep(3)
        subprocess.run(['xcrun','simctl','io',device,'screenshot',str(output/(screen+'.png'))],check=True)
        subprocess.run(['xcrun','simctl','terminate',device,'com.barvikha.interface.preview'],check=True)
    (output/'scope.json').write_text(json.dumps(dict(scope='Actual UIKit interface on iPhone simulator; fixture profile; no engine or device gameplay',screens=['pause','settings','loading']),indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();run(a.engine,a.output)
