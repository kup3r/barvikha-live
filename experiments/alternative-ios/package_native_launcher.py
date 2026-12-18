"""Package the integrated source client; never includes raw game archives."""
from pathlib import Path
import hashlib,json,plistlib,subprocess,sys,zipfile,shutil

root=Path(sys.argv[1]).resolve();out=Path(sys.argv[2]).resolve();out.mkdir(parents=True,exist_ok=True)
report=json.loads((root/'barvikha-native-patch.json').read_text())
launcher_root=Path(__file__).resolve().parents[2]
launcher_commit=subprocess.check_output(['git','-C',str(launcher_root),'rev-parse','HEAD'],text=True).strip()
report['launcherCommit']=launcher_commit
report['launcherSourceURL']='https://github.com/kup3r/barvikha-live/tree/'+launcher_commit
app=root/'local-only/native-build/Build/Products/Release-iphoneos/ZGTASA.app'
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info['CFBundleIdentifier']=='com.barvikha.revival.ios'
assert info['CFBundleShortVersionString']==report['version'] and int(info['CFBundleVersion'])==report['build']
assert info['CFBundleSupportedPlatforms']==['iPhoneOS']
assert subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()==report['engineCommit']
zip_license=Path(__file__).resolve().parents[2]/'ios/Resources/ZIPFoundation-LICENSE.txt'
shutil.copy2(zip_license,app/'ZIPFoundation-LICENSE.txt')
files=[p for p in app.rglob('*') if p.is_file()]
assert not any(p.suffix.lower() in {'.iso','.img','.dff','.txd','.ipa'} for p in files)
assert not any('resa' in p.name.lower() or 'alloader' in p.name.lower() for p in files)
executable=(app/info['CFBundleExecutable']).read_bytes()
assert executable[:4]==bytes.fromhex('cffaedfe') and int.from_bytes(executable[4:8],'little')==0x100000c
namespace_path=root.parent/'namespace-evidence/model-namespace-validation.json'
namespace=json.loads(namespace_path.read_text())
assert namespace['status']=='PASS' and namespace['checks']==667 and namespace['pedestrians']==300
assert namespace['contentID']==json.loads((app/'model-expansion.json').read_text())['contentID']
report['modelNamespaceValidation']=namespace
shutil.copy2(namespace_path,out/'model-namespace-validation.json')
ipa=out/('Barvikha-'+report['version']+'-native-unsigned.ipa')
with zipfile.ZipFile(ipa,'w',compression=zipfile.ZIP_DEFLATED) as z:
    for file in files:z.write(file,'Payload/ZGTASA.app/'+file.relative_to(app).as_posix())
with zipfile.ZipFile(ipa) as z:assert z.testzip() is None
report.update(bytes=ipa.stat().st_size,sha256=hashlib.sha256(ipa.read_bytes()).hexdigest(),
    bundleID=info['CFBundleIdentifier'],minimumIOS=info['MinimumOSVersion'],ReSAIncluded=False,gameCacheBundled=False,
    runtimeValidationRequired=True,physicalIPhoneTested=False)
expansion=app/'model-expansion.json'
if expansion.exists():
    models=json.loads(expansion.read_text());blob=app/models['filename']
    assert blob.stat().st_size==models['bytes'] and hashlib.sha256(blob.read_bytes()).hexdigest()==models['sha256']
    report.update(gameCacheBundled=True,bundledModelExpansion=models,rawSourceCacheBundled=False)
(out/'native-launcher-validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
for file in ['LICENSE','NOTICE.md','native-samp/LICENSE','native-samp/LICENSE-GO.md','native-samp/NOTICE.md',
    'native-samp/PROVENANCE.md','native-installer/NOTICE.md','native-installer/vendor/unshield/LICENSE',
    'native-audio/THIRD_PARTY_NOTICES.md','native-audio/vendor/libogg-1.3.6/COPYING','native-audio/vendor/libvorbis-1.3.7/COPYING']:
    target=out/'notices'/file;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/file,target)
shutil.copy2(zip_license,out/'notices/ZIPFoundation-LICENSE.txt')
patch=subprocess.check_output(['git','-C',str(root),'diff','--binary'])
(out/'engine-source.patch').write_bytes(patch)
source=out/'source-changes';source.mkdir(exist_ok=True)
for folder in ['BarvikhaLauncher']:
    shutil.copytree(root/'ios/App'/folder,source/folder,dirs_exist_ok=True)
(out/'SOURCE.txt').write_text('Engine: https://github.com/zemabinks/ZGTA-SA/tree/'+report['engineCommit']+
    '\nLauncher and integration: '+report['launcherSourceURL']+'\nAGPL-3.0; engine-source.patch and source-changes contain the adaptation.\n'+
    'Cache converted separately from the owner-provided Android resources. No Mac HTTP backend or ZGTA website account is required.\n',encoding='utf-8')
print('Packaged integrated native launcher',ipa.stat().st_size,'bytes',report['sha256'])
