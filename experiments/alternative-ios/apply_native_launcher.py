"""Compose our launcher with the pinned source engine, without ReSA binaries.

The Barvikha profile has detailed cells and no fabricated far LOD. Its actual
bootstrap cell, images, COL, indexed actors and bind poses still get verified.
"""
from pathlib import Path
import argparse,hashlib,json,os,plistlib,shutil,subprocess

PIN='033fd7e8a4ea8bf475858100cb67d63718fa9406'
LAUNCHER_VERSION='0.29.1'
LAUNCHER_BUILD=40
def replace(path,before,after):
    text=path.read_text(encoding='utf-8')
    if text.count(before)!=1:raise ValueError('Pinned patch anchor mismatch: '+str(path)+' / '+before[:70])
    path.write_text(text.replace(before,after),encoding='utf-8')

def apply(candidate):
    here=Path(__file__).resolve().parent;launcher=here.parents[1];app=candidate/'ios/App'
    head=subprocess.check_output(['git','-C',str(candidate),'rev-parse','HEAD'],text=True).strip()
    if head!=PIN:raise ValueError('Unexpected engine source revision')
    target=app/'BarvikhaLauncher';target.mkdir(exist_ok=True)
    for name in ['LauncherModel.swift','GameResourceInstaller.swift','ExternalClient.swift','BarvikhaLauncherApp.swift']:
        shutil.copy2(launcher/'ios/Sources'/name,target/name)
    ui=target/'BarvikhaLauncherApp.swift'
    replace(ui,'@main struct BarvikhaLauncherApp: App','struct OriginalLauncherApp: App')
    replace(ui,'    @ObservedObject var model: LauncherModel','    @ObservedObject var model: LauncherModel\n    var nativePlay:(()->Bool)? = nil\n    var nativeDiagnostics:(()->Void)? = nil')
    replace(ui,'{ showFiles = true }.disabled(model.resourceBusy)','{ if nativePlay?() != true { showFiles = true } }.disabled(model.resourceBusy)')
    replace(ui,'            if !graphicsTab {','''            if let nativeDiagnostics {
                Button("СЕРВЕР И КЭШ",action:nativeDiagnostics).buttonStyle(.plain).canvasFont("TTNorms-Bold",size:13).foregroundStyle(.yellow).canvasFrame(width:270,height:27).canvasPosition(x:x+470,y:433)
            }
            if !graphicsTab {''')
    text=ui.read_text(encoding='utf-8')
    text=text.replace('Text(model.installedResources == nil ? "Полный кэш ещё не установлен · встроенный клиент не подключён" : model.resourceStatus)','Text(model.resourceStatus)')
    text=text.replace('{ showSettings = false; showFiles = true }','{ showSettings = false; nativeDiagnostics?() }')
    text=text.replace('Параметры игры сохраняются. Встроенный движок пока не подключён.','Параметры применяются к встроенному движку при запуске игры.')
    text=text.replace('            if model.needsReSAInstall { Button("Официальный сайт ReSA") { model.openReSADownload() } }\n','')
    start=text.index('    private func files(_ g: LauncherGeometry) -> some View {')
    end=text.index('    private func serverPicker(',start)
    text=text[:start]+'''    private func files(_ g: LauncherGeometry) -> some View {
        ZStack {
            dim(g) { showFiles=false }
            Button("Открыть сервер и кэш") { showFiles=false;nativeDiagnostics?() }.buttonStyle(.borderedProminent)
        }
    }

'''+text[end:]
    assert 'ReSA' not in text and 'model.installResources()' not in text
    ui.write_text(text,encoding='utf-8')
    shutil.copy2(here/'NativeBarvikhaHost.swift',target/'NativeBarvikhaHost.swift')
    resources=app/'BarvikhaResources';resources.mkdir(exist_ok=True)
    expansion=os.environ.get('BARVIKHA_EXPANSION_PATH')
    if expansion:
        folder=Path(expansion).resolve();meta=json.loads((folder/'model-expansion.json').read_text())
        bundle=folder/meta['filename']
        assert meta['schema']==1 and meta['filename']=='Barvikha-model-expansion.zip'
        assert bundle.stat().st_size==meta['bytes'] and hashlib.sha256(bundle.read_bytes()).hexdigest()==meta['sha256']
        for name in ['model-expansion.json',meta['filename']]:shutil.copy2(folder/name,resources/name)
    for name in ['LauncherAssets.xcassets','Fonts']:
        if (launcher/'ios/Resources'/name).exists():shutil.copytree(launcher/'ios/Resources'/name,resources/name,dirs_exist_ok=True)
    shutil.copy2(launcher/'config/launcher.json',resources/'launcher.json')
    for file in (launcher/'ios/Resources').glob('*.png'):shutil.copy2(file,resources/file.name)
    seed={}
    endpoint=os.environ.get('BARVIKHA_TEST_ENDPOINT','').strip()
    if endpoint:
        host,port=endpoint.rsplit(':',1);assert 0<int(port)<65536
        seed.update(customServerHost=host,customServerPort=port)
        config=json.loads((resources/'launcher.json').read_text(encoding='utf-8'))
        config['servers']=[dict(id=1,name='Live',host=host,port=int(port))]
        (resources/'launcher.json').write_text(json.dumps(config,ensure_ascii=False),encoding='utf-8')
    (resources/'native-bootstrap.json').write_text(json.dumps(seed),encoding='utf-8')
    replace(app/'App.swift','window.rootViewController = MainMenuViewController()','window.rootViewController = NativeBarvikhaLauncherController()')
    gameplay=app/'NativeGameViewController.swift'
    replace(gameplay,'lines.suffix(3).joined','lines.suffix(max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))).joined')
    replace(gameplay,'        let snapshot = appSettings.snapshot','''        let snapshot = appSettings.snapshot
        chatFeed.numberOfLines = max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))
        chatFeed.heavy = UserDefaults.standard.bool(forKey:"boldGameFont")''')
    verifier=app/'NativePreparedRuntimeVerifier.swift'
    replace(verifier,'static let identity = "zgta-prepared-v1-runtime-v1"','static let identity = "barvikha-prepared-runtime-v2"')
    replace(verifier,'            let physics = try object("game/native/vehicles.physics.json")','''            let physics = try object("game/native/vehicles.physics.json")
            guard let classes=physics["materialClasses"] as? [Int],classes.count==256,
                  classes.allSatisfy({(-1...255).contains($0)}) else {
                throw Failure.invalid("vehicles.physics.json","missing physical cell material classes")
            }''')
    replace(verifier,'            let path = "game/world/index.json"','''            let path = "game/world/index.json"
            let barvikha = index["sourceProfile"] as? String == "barvikha-mobile-v16"
            let bootstrap = barvikha ? "c136" : "c59"
            if barvikha {
                guard index["farPolicy"] as? String == "detail-only",
                      integer(index["bootstrapCell"]) == 136 else { throw Failure.invalid(path,"invalid Barvikha world profile") }
                _ = try object("game/world/source-report.json")
            }''')
    replace(verifier,'(1...64).contains(tiles.count)','(barvikha ? (0...64):(1...64)).contains(tiles.count)')
    replace(verifier,'if key == "t2" || key == "c59" {','if (!barvikha && key == "t2") || key == bootstrap {')
    replace(verifier,'guard seen.contains("t2"), seen.contains("c59") else','guard (barvikha || seen.contains("t2")), seen.contains(bootstrap) else')
    renderer=app/'NativeWorldRenderer.swift'
    replace(renderer,'    private var insideCells: Set<Int> = []','''    private var insideCells: Set<Int> = []
    private var preparedExteriorCells:Set<Int>?
    private var preparedFarTiles:Set<String>?''')
    replace(renderer,'if !indoors || insideCells.contains(number) { detailNames.insert("\\(prefix)\\(number)") }','if indoors ? insideCells.contains(number):(preparedExteriorCells?.contains(number) ?? true) { detailNames.insert("\\(prefix)\\(number)") }')
    replace(renderer,'if !indoors || insideCells.contains(number){physicalNames.insert("\\(prefix)\\(number)")}','if indoors ? insideCells.contains(number):(preparedExteriorCells?.contains(number) ?? true){physicalNames.insert("\\(prefix)\\(number)")}')
    replace(renderer,'        if indoors { far = [] }','        if let available = preparedFarTiles { far.formIntersection(available) }\n        if indoors { far = [] }')
    replace(renderer,'                self.worldLOD=lod','''                self.worldLOD=lod
                if document["sourceProfile"] as? String == "barvikha-mobile-v16" {
                    let detail = (document["detail"] as? [String:Any])?["cells"] as? [[String:Any]] ?? []
                    self.preparedExteriorCells = Set(detail.compactMap{$0["cell"] as? Int})
                    self.preparedFarTiles = Set((document["tiles"] as? [[String:Any]] ?? []).compactMap{$0["name"] as? String})
                } else { self.preparedExteriorCells=nil;self.preparedFarTiles=nil }''')
    from apply_mobile_controls import patch as patch_mobile_controls
    patch_mobile_controls(app)
    from apply_barvikha_interface import patch as patch_barvikha_interface
    patch_barvikha_interface(app)
    from apply_native_chat import patch as patch_native_chat
    patch_native_chat(app)
    from apply_player_names import patch as patch_player_names
    patch_player_names(app)
    from apply_stage2 import patch as patch_stage2
    patch_stage2(app)
    from apply_stage4 import patch as patch_stage4
    patch_stage4(app)
    from apply_stage5 import patch as patch_stage5
    patch_stage5(app)
    from apply_model_namespace_fix import patch as patch_model_namespace
    patch_model_namespace(app)
    from apply_phone import patch as patch_phone
    patch_phone(app)
    from apply_graphics_options import patch as patch_graphics_options
    patch_graphics_options(app)
    from apply_road_map import patch as patch_road_map
    patch_road_map(app)
    project=candidate/'ios/project.yml'
    replace(project,'\ntargets:\n','''
packages:
  ZIPFoundation:
    path: ../../zipfoundation
targets:
''')
    replace(project,'PRODUCT_BUNDLE_IDENTIFIER: com.zema.zgtasa','PRODUCT_BUNDLE_IDENTIFIER: com.barvikha.revival.ios')
    replace(project,'    dependencies:\n','    dependencies:\n      - package: ZIPFoundation\n')
    info=app/'Info.plist';p=plistlib.loads(info.read_bytes())
    p.update(CFBundleDisplayName='Барвиха Live',CFBundleShortVersionString=LAUNCHER_VERSION,CFBundleVersion=str(LAUNCHER_BUILD),
        NSLocalNetworkUsageDescription='Подключение к локальному тестовому серверу, если его адрес задан в настройках.',
        UIAppFonts=['ttnorms_bold.ttf','ttnorms_extralight.ttf','ttnorms_bolditalic.ttf','ttnorms_blackitalic.ttf'])
    info.write_bytes(plistlib.dumps(p))
    # Raw file hashes include private bootstrap endpoints. Do not print its contents.
    changed=subprocess.check_output(['git','-C',str(candidate),'diff','--name-only'],text=True).splitlines()
    report={'engineCommit':PIN,'version':LAUNCHER_VERSION,'build':LAUNCHER_BUILD,'bundleID':p['CFBundleIdentifier'],
        'launcherIntegrated':True,'resourceProfile':'barvikha-mobile-v16','firstInstall':'public HTTPS full source cache, then verified prepared runtime',
        'sourceFiles':{name:hashlib.sha256((candidate/name).read_bytes()).hexdigest() for name in changed},
        'deviceGameplayValidated':False}
    (candidate/'barvikha-native-patch.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print('Integrated our launcher, verified prepared-resource route and direct SA-MP entry')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('candidate',type=Path);a=p.parse_args();apply(a.candidate)
