"""Render the real UIKit pause/settings/loading on an iPhone simulator.

The profile is a labeled UI fixture, not evidence of real server gameplay.
"""
from pathlib import Path
import argparse,json,os,platform,plistlib,re,shutil,subprocess,time

def run(engine,output):
    output=output.resolve();output.mkdir(parents=True,exist_ok=True)
    source=output/'App';source.mkdir(exist_ok=True);here=Path(__file__).resolve().parent
    from apply_native_launcher import apply
    apply(engine)
    from check_native_names import run as check_names
    check_names(engine,output/'name-checks')
    shutil.copy2(output/'name-checks/player-names-validation.json',output/'player-names-validation.json')
    shutil.copy2(here/'NativeBarvikhaInterface.swift',source/'NativeBarvikhaInterface.swift')
    shutil.copy2(here/'NativeBarvikhaPauseActions.swift',source/'NativeBarvikhaPauseActions.swift')
    shutil.copy2(here/'NativeBarvikhaLatency.swift',source/'NativeBarvikhaLatency.swift')
    shutil.copy2(here/'NativeBarvikhaChatPanel.swift',source/'NativeChatPanel.swift')
    shutil.copy2(here/'NativeBarvikhaChatRouting.swift',source/'NativeBarvikhaChatRouting.swift')
    shutil.copy2(here/'NativeBarvikhaChatFontSize.swift',source/'NativeBarvikhaChatFontSize.swift')
    shutil.copy2(here/'NativeBarvikhaNameTags.swift',source/'NativeBarvikhaNameTags.swift')
    for name in ['NativeBarvikhaClientState','NativeBarvikhaDialogs','NativeBarvikhaInventory','NativeBarvikhaChatStyle','NativeBarvikhaMapIntent','NativeBarvikhaPhone','NativeBarvikhaPhoneActions']:
        shutil.copy2(here/(name+'.swift'),source/(name+'.swift'))
    for name in ['NativeSAMPServerUI','NativeSAMPProtocol','NativeSAMPTextCodec','NativeCityMapViewController']:
        shutil.copy2(engine/'ios/App'/(name+'.swift'),source/(name+'.swift'))
    shutil.copy2(engine/'ios/App/NativeAppSettings.swift',source/'NativeAppSettings.swift')
    for name in ['NativeGameHUD','NativeHUDAssetOwner','ServerAddress','NativeRadarTileGrid']:
        shutil.copy2(engine/'ios/App'/(name+'.swift'),source/(name+'.swift'))
    aim=(engine/'ios/App/NativeLocalShots.swift').read_text().split('/// Event-time bullet geometry.',1)[0]
    (source/'NativeAimProjection.swift').write_text(aim)
    (source/'FixtureResourceBinding.swift').write_text('''import Foundation
import CoreGraphics
// Only the resource binding/context is inert; HUD layout/drawing is the actual app class.
final class NativeResourceStore {
 enum Mode:String {case installed}
 struct RuntimeBinding:Equatable {
  var generation=UUID(),mode=Mode.installed
  var contentID:String?="fixture",developmentOrigin:String?=nil
  var playable=true
 }
 static let shared=NativeResourceStore()
 let runtimeBinding=RuntimeBinding()
}
enum NativeWorldEnvironment {static func gameHour()->Float {12}}
enum NativeOriginalGameplayHUD {
 struct Metrics {let widths:[Int],fixed:Int,space:Int}
 struct Assets {let font1:CGImage,font2:CGImage,metrics1:Metrics,metrics2:Metrics,sprites:[String:CGImage]}
}
''')
    art=source/'BarvikhaArt';shutil.copytree(here.parent/'embedded-launcher/Resources/HUD',art,dirs_exist_ok=True)
    shutil.copy2(here.parent/'embedded-launcher/Resources/engine_loading.png',art/'engine_loading.png')
    shutil.copytree(here.parents[1]/'ios/Resources/Fonts',source/'Fonts',dirs_exist_ok=True)
    (source/'App.swift').write_text('''import UIKit
import simd
final class HUDPreview:UIViewController {
 let hud=NativeGameHUD()
 override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
 override var prefersStatusBarHidden:Bool {true}
 override func viewDidLoad() {
  super.viewDidLoad();view.backgroundColor=UIColor(white:0.23,alpha:1);view.addSubview(hud)
  hud.radar.circular=false;hud.radar.position=SIMD2(7,20);hud.radar.mapImage=BarvikhaArt.image("radar_atlas")
  hud.updateVitals(health:100,armour:0);hud.updateCash(0);hud.updateClock(hour:12)
  hud.loadWeaponIcon(server:.installedResources,weapon:0)
  let label=BarvikhaArt.label("Предпросмотр HUD · игровой мир не запущен",size:12)
  label.tag=50;view.addSubview(label)
 }
 override func viewDidLayoutSubviews() {
  super.viewDidLayoutSubviews();let safe=view.bounds.inset(by:view.safeAreaInsets)
  hud.frame=CGRect(x:safe.minX+12,y:safe.minY+5,width:safe.width-24,height:safe.height-5)
  view.viewWithTag(50)?.frame=CGRect(x:safe.minX+20,y:safe.maxY-35,width:safe.width-40,height:25)
 }
}
final class LoadingPreview:UIViewController {
 override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
 override var prefersStatusBarHidden:Bool {true}
 override func viewDidLoad() {
  super.viewDidLoad();let loading=BarvikhaEngineLoadingView(frame:view.bounds)
  loading.autoresizingMask=[.flexibleWidth,.flexibleHeight];view.addSubview(loading)
  loading.update(completed:4,total:6,connected:true,failure:nil)
 }
}
@main final class PreviewDelegate:UIResponder,UIApplicationDelegate {
 var window:UIWindow?
 func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?)->Bool {
  let screen=CommandLine.arguments.first(where:{$0.hasPrefix("--screen=")})?.split(separator:"=").last.map(String.init) ?? "pause"
  let controller:UIViewController
  if screen=="settings" {controller=NativeBarvikhaOptionsController(settings:.shared)}
  else if screen=="hud" {controller=HUDPreview()}
  else if screen=="loading" {controller=LoadingPreview()}
  else if screen=="chat" {
   let chat=NativeChatPanel()
   chat.update(["Предпросмотр чата · сервер не подключён", "{FFC35C}[A] [Ст.Модератор] Анатолий_Барвин[1]: Привет всем", "(( Тестовый_Игрок[0]: Проверка русского текста ))"])
   controller=chat
  }
  else if screen=="names" {controller=NamesPreview()}
  else if screen=="inventory" {controller=NativeBarvikhaInventoryController(snapshot:.init(token:1,capacity:48,items:[]),name:"Тестовый_Игрок")}
  else if screen=="dialog" {controller=NativeSAMPDialogController(dialog:.init(id:100,style:.list,title:"Анимации",button1:"Выбрать",button2:"Закрыть",message:"Помахать рукой\\nПрисесть\\nСесть\\nСесть на корточки\\nСесть на землю\\nЛечь"),onResponse:{_ in true})}
  else if screen=="registration" {controller=NativeSAMPDialogController(dialog:.init(id:1501,style:.password,title:"Регистрация",button1:"Продолжить",button2:"Выход",message:"Новый аккаунт: Kuper_Test\\nПридумайте пароль: 8–32 символа.\\nПовторите пароль на следующем шаге."),onResponse:{_ in false})}
  else if screen=="phone" {controller=NativeBarvikhaPhoneController(supported:true)}
  else if screen=="map" {
   let map=NativeCityMapViewController(image:BarvikhaArt.image("radar_atlas"),position:SIMD2(806,2422),players:[],vehicles:[],target:nil)
   let places:[BarvikhaPlace]=[.init(id:1,category:0,name:"Правительство",x:-326.75,y:1748.25,z:4.05),.init(id:2,category:1,name:"Полиция",x:298.25,y:1498.25,z:4.05),.init(id:4,category:2,name:"Автовокзал",x:806.25,y:2422.25,z:8.128)]
   var favorites=BarvikhaGPSFavorites()
   _=favorites.toggle(4,in:places)
   map.updatePlaces(places,favorites:favorites)
   map.onToggleFavorite={id in
    let change=favorites.toggle(id,in:places)
    return (favorites,change)
   }
   controller=map
  }
  else {
   let pause=NativeBarvikhaPauseController(profile:.init(nickname:"Kuper_Test",id:"0",cash:"0",health:100,armour:0))
   pause.onShortcut={_ in} // Visual fixture only, no network.
   controller=pause
  }
  let window=UIWindow(frame:UIScreen.main.bounds);window.rootViewController=controller;window.makeKeyAndVisible();self.window=window
  func capture(_ attempt:Int=0) {
   let bounds=controller.view.bounds
   if screen=="chat" || screen=="registration" {
    let height=controller.view.keyboardLayoutGuide.layoutFrame.height
    if height<100 && attempt<40 {DispatchQueue.main.asyncAfter(deadline:.now()+0.25){capture(attempt+1)};return}
   }
   guard controller.view.window != nil,bounds.width>bounds.height else{
    if attempt<480 {DispatchQueue.main.asyncAfter(deadline:.now()+0.25){capture(attempt+1)}}
    return
   }
   controller.view.layoutIfNeeded()
   let picture=UIGraphicsImageRenderer(bounds:bounds).image{_ in
    controller.view.drawHierarchy(in:bounds,afterScreenUpdates:true)
   }
   let directory=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
   do {
    try picture.pngData()!.write(to:directory.appendingPathComponent(screen+".png"),options:.atomic)
    var info:[String:Any]=["screen":screen,"width":bounds.width,"height":bounds.height,"windowAttached":true,
      "scope":"Actual UIKit view rendered in the running iPhone simulator; no game world or touch test"]
    if screen=="chat" || screen=="registration" {
     func field(_ view:UIView)->UITextField? {
      if let input=view as? UITextField {return input}
      for child in view.subviews {if let input=field(child) {return input}}
      return nil
     }
     info["nativeTextFieldFirstResponder"]=field(controller.view)?.isFirstResponder ?? false
     info["keyboardHeight"]=controller.view.keyboardLayoutGuide.layoutFrame.height
     info["channels"]=BarvikhaChatChannel.allCases.map{$0.title}
    }
    try JSONSerialization.data(withJSONObject:info).write(to:directory.appendingPathComponent(screen+".json"),options:.atomic)
   } catch {print("Preview capture failed:",error)}
  }
  DispatchQueue.main.asyncAfter(deadline:.now()+3){capture()}
  return true
 }
}
''')
    with (source/'App.swift').open('a') as file:
        file.write('''
final class NamesPreview:UIViewController {
 let tags=BarvikhaNameTagsView(frame:.zero)
 override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
 override var prefersStatusBarHidden:Bool {true}
 override func viewDidLoad() {
  super.viewDidLoad();view.backgroundColor=UIColor(white:0.15,alpha:1);view.addSubview(tags)
  let label=BarvikhaArt.label("Предпросмотр подписей · игровой мир не запущен",size:14)
  label.tag=900;view.addSubview(label)
 }
 override func viewDidLayoutSubviews() {
  super.viewDidLayoutSubviews();tags.frame=view.bounds
  tags.update([.init(id:"0",name:"Анатолий_Барвин",point:SIMD2(0.3,0.45),health:100),
               .init(id:"1",name:"Anatoliy_Barvin",point:SIMD2(0.7,0.6),health:100)])
  view.viewWithTag(900)?.frame=CGRect(x:60,y:30,width:view.bounds.width-120,height:35)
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
            '-configuration','Debug','-jobs','2','ONLY_ACTIVE_ARCH=YES','ARCHS='+platform.machine(),'-derivedDataPath',str(output/'build'),'CODE_SIGNING_ALLOWED=NO','build'],stdout=log,stderr=subprocess.STDOUT,check=True)
    runtimes=json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','--json']))['runtimes']
    choices=[r for r in runtimes if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')]
    choices.sort(key=lambda r:tuple(map(int,r['version'].split('.'))),reverse=True)
    if not choices:raise RuntimeError('No available iOS simulator runtime')
    subprocess.run(['defaults','write','com.apple.iphonesimulator','ConnectHardwareKeyboard','-bool','false'],check=True)
    # A hosted VM can stall forever at "Waiting on System App" before our app
    # is even installed. Retry only devices created by this test; allow an
    # available older runtime as a fallback and record which one actually ran.
    for attempt in range(3):
        runtime=choices[min(attempt,len(choices)-1)]
        print('Simulator boot attempt',attempt+1,'runtime',runtime['version'],flush=True)
        device=subprocess.check_output(['xcrun','simctl','create','Barvikha interface review','com.apple.CoreSimulator.SimDeviceType.iPhone-13',runtime['identifier']],text=True).strip()
        try:
            subprocess.run(['xcrun','simctl','boot',device],check=True,timeout=45)
            subprocess.run(['xcrun','simctl','bootstatus',device,'-b'],check=True,timeout=300)
            break
        except (subprocess.TimeoutExpired,subprocess.CalledProcessError) as error:
            print('Hosted simulator boot did not complete:',type(error).__name__,flush=True)
            for action in ['shutdown','delete']:
                try:subprocess.run(['xcrun','simctl',action,device],timeout=30,check=False)
                except subprocess.TimeoutExpired:print('Simulator cleanup timed out:',action,flush=True)
    else:raise RuntimeError('Hosted simulator could not boot after three bounded attempts; application build is preserved')
    subprocess.run(['xcrun','simctl','install',device,str(output/'build/Build/Products/Debug-iphonesimulator/BarvikhaPreview.app')],check=True)
    container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',device,'com.barvikha.interface.preview','data'],text=True).strip())/'Documents'
    try:
        for screen in ['loading','hud','pause','settings','chat','names','dialog','registration','inventory','phone','map']:
            for suffix in ['.png','.json']:(container/(screen+suffix)).unlink(missing_ok=True)
            launch=subprocess.check_output(['xcrun','simctl','launch',device,'com.barvikha.interface.preview','--screen='+screen],text=True)
            print(launch.strip(),flush=True)
            deadline=time.monotonic()+150
            while not (container/(screen+'.json')).exists() and time.monotonic()<deadline:time.sleep(0.5)
            for suffix in ['.png','.json']:shutil.copy2(container/(screen+suffix),output/(screen+suffix))
            if screen in ['chat','registration']:
                evidence=json.loads((output/(screen+'.json')).read_text())
                assert evidence['nativeTextFieldFirstResponder'] and evidence['keyboardHeight']>100,evidence
                subprocess.run(['xcrun','simctl','io',device,'screenshot',str(output/(screen+'-system.png'))],check=True)
            subprocess.run(['xcrun','simctl','terminate',device,'com.barvikha.interface.preview'],check=True)
    finally:
        for path in (Path.home()/'Library/Logs/DiagnosticReports').glob('BarvikhaPreview*'):
            if path.is_file():shutil.copy2(path,output/path.name)
        with (output/'runtime.log').open('w') as log:
            try:
                subprocess.run(['xcrun','simctl','spawn',device,'log','show','--last','2m','--style','compact','--predicate','process == "BarvikhaPreview"'],stdout=log,stderr=subprocess.STDOUT,timeout=30)
            except subprocess.TimeoutExpired:
                print('Simulator log collection exceeded 30 seconds; rendered screen evidence is preserved.',flush=True)
    (output/'scope.json').write_text(json.dumps(dict(scope='Actual UIKit interface, native secure registration/chat fields, phone, inventory and map on iPhone simulator; fixture profile; no engine, live messages or device gameplay',simulatorRuntime=runtime['version'],bootAttempts=attempt+1,screens=['pause','settings','loading','hud','chat','names','dialog','registration','inventory','phone','map']),indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();run(a.engine,a.output)
