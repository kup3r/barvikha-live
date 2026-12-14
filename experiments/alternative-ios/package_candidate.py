"""Package a pinned independent candidate with any declared source adaptation.

This is not the Barvikha launcher and contains no prepared game resources.
"""
from pathlib import Path
import sys,plistlib,zipfile,hashlib,json,subprocess

source=Path(sys.argv[1]).resolve();out=Path(sys.argv[2]).resolve()
commit='033fd7e8a4ea8bf475858100cb67d63718fa9406'
assert subprocess.check_output(['git','-C',str(source),'rev-parse','HEAD'],text=True).strip()==commit
patch_path=source/'barvikha-entry-patch.json'
patch=json.loads(patch_path.read_text()) if patch_path.exists() else None
if patch:
    assert patch['variant']=='local-files-entry' and patch['upstreamCommit']==commit
    assert set(patch['changedFiles'])=={'ios/App/HomeViewController.swift','ios/App/NativeLegacyEntryRoute.swift'}
    for name,digest in patch['changedFiles'].items():
        assert hashlib.sha256((source/name).read_bytes()).hexdigest()==digest
app=source/'local-only/native-build/Build/Products/Release-iphoneos/ZGTASA.app'
assert app.is_dir()
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info['CFBundleIdentifier']=='com.zema.zgtasa'
assert info['CFBundleSupportedPlatforms']==['iPhoneOS']
assert (app/info['CFBundleExecutable']).is_file()
paths=[p for p in app.rglob('*') if p.is_file()]
assert not any(p.suffix.lower() in {'.iso','.img','.dff','.txd','.ipa'} for p in paths)
assert not any('alyn_resa' in p.as_posix().lower() or 'alloader.framework' in p.as_posix().lower() for p in paths)
out.mkdir(parents=True,exist_ok=True)
ipa=out/('ZGTA-local-files-entry-unsigned.ipa' if patch else 'ZGTA-source-candidate-unsigned.ipa')
with zipfile.ZipFile(ipa,'w',compression=zipfile.ZIP_DEFLATED) as z:
    for p in paths:z.write(p,'Payload/ZGTASA.app/'+p.relative_to(app).as_posix())
with zipfile.ZipFile(ipa) as z:assert z.testzip() is None
report={'upstream':'https://github.com/zemabinks/ZGTA-SA','commit':commit,'bundleID':info['CFBundleIdentifier'],
        'minimumOS':info['MinimumOSVersion'],
        'candidateOnly':True,'integratedWithBarvikhaLauncher':False,'barvikhaCacheAdapted':False,
        'entryAdaptation':patch,
        'physicalIPhoneTestedByUs':False,'actualServerJoinVerifiedByUs':False,
        'gameFilesIncluded':False,'ReSAFrameworksIncluded':False,
        'bytes':ipa.stat().st_size,'sha256':hashlib.sha256(ipa.read_bytes()).hexdigest()}
(out/'candidate-validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
for name in ['LICENSE','NOTICE.md']:
    (out/name).write_bytes((source/name).read_bytes())
for name in ['native-samp/LICENSE','native-samp/LICENSE-GO.md','native-samp/NOTICE.md',
             'native-samp/PROVENANCE.md','native-installer/NOTICE.md',
             'native-installer/vendor/unshield/LICENSE','native-audio/THIRD_PARTY_NOTICES.md',
             'native-audio/vendor/libogg-1.3.6/COPYING','native-audio/vendor/libvorbis-1.3.7/COPYING',
             'native-physics/Cargo.toml','native-physics/Cargo.lock']:
    target=out/'notices'/name
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_bytes((source/name).read_bytes())
description='Local-files entry adaptation included in source-changes/' if patch else 'Unmodified upstream source'
if patch:
    (out/'source-changes').mkdir(exist_ok=True)
    for name in patch['changedFiles']:
        (out/'source-changes'/Path(name).name).write_bytes((source/name).read_bytes())
    (out/'source-changes'/'barvikha-entry-patch.json').write_bytes(patch_path.read_bytes())
(out/'SOURCE.txt').write_text(f'ZGTA:SA base source: https://github.com/zemabinks/ZGTA-SA/tree/{commit}\n{description}.\nAGPL-3.0. Research candidate only; not a finished Barvikha client.\nNo game assets included. See upstream third-party notices.\n',encoding='utf-8')
print(json.dumps(report,indent=2))
