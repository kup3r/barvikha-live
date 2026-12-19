"""Create a local review package, without databases, runtime config or secrets."""
from pathlib import Path
import argparse,zipfile,hashlib,json,struct,tempfile
from bcrypt_dependency import install,VERSION,COMMIT,ASSETS

def package(amx:Path,output:Path,owner_key:Path|None=None):
    source=Path(__file__).resolve().parent;data=amx.read_bytes()
    assert amx.name=='barviha.amx' and struct.unpack_from('<H',data,4)[0]==0xF1E0
    root=amx.resolve().parents[1];bridge=root/'filterscripts/bv_console.amx'
    assert struct.unpack_from('<H',bridge.read_bytes(),4)[0]==0xF1E0
    assert (root/'gamemodes/barviha.pwn').read_text(encoding='cp1251')==(source/'gamemodes/barviha.pwn').read_text(encoding='utf-8')
    output.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='barviha-package-') as temp:
        dependencies=Path(temp);cache=root.parent/'bcrypt-cache'
        for platform in ['windows','linux']:install(dependencies,cache,platform)
        linux=(dependencies/'plugins/samp_bcrypt.so').read_bytes()
        assert linux[:5]==b'\x7fELF\x01','Expected x86 Linux ELF32 plugin'
        with zipfile.ZipFile(output,'w',compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr('gamemodes/barviha.amx',data)
            z.write(bridge,'filterscripts/bv_console.amx')
            for name in ['README.txt','STAGE1.md','STAGE2.md','STAGE3.md','STAGE4.md','STAGE5.md','NATIVE-UI-PROTOCOL.md','config.openmp.example.json','server.cfg.example','gamemodes/barviha.pwn','include/bv_family.inc','include/bv_map_markers.inc','GPS_MARKERS.md','tests/map_marker_checks.pwn','FAMILIES.md','tests/family_checks.pwn','filterscripts/bv_console.pwn','prepare.py','bcrypt_dependency.py','make_package.py','stage1_test.py','migration_test.py','smoke_test.py','tests/stage1_test.pwn','tests/stage2_prefix.pwn','tests/stage2_checks.pwn','tests/stage3_jobs.pwn','tests/stage4_checks.pwn','tests/stage5_checks.pwn','tests/stage5_bank.pwn','tests/stage5_moderation.pwn','tests/stage1-schema.sql','tests/stage2_migration.pwn']:
                z.write(source/name,name)
            for name in ['plugins/samp_bcrypt.dll','plugins/samp_bcrypt.so','barvikha-includes/samp_bcrypt.inc','bcrypt-LICENSE.txt']:
                z.write(dependencies/name,name)
            docs=source.parent if (source.parent/'COVERAGE.md').exists() else source
            for name in ['COVERAGE.md','DECISIONS.md']:z.write(docs/name,name)
            reports=docs/'research' if (docs/'research').exists() else docs/'validation'
            for name in ['stage5-server-validation.json','stage5-server-smoke.json','stage5-migration-validation.json','stage5-gps-validation.json']:
                z.write(reports/name,'validation/'+name)
            z.writestr('scriptfiles/bv_names/README.txt','Optional legacy name preferences: preserve existing files. Accounts now live in scriptfiles/barviha_accounts.sqlite3, created by the server. No database is distributed.\n')
            manifest={'gamemode':'Barviha Stage 5 / 0.8','schemaVersion':7,'nativeUIRequires':'iOS 0.22.0(30) for map-close teleport; 0.21 supports expanded models/coloured chat, basic dialogs and Divo also support 0.18','runtimeTested':'open.mp v1.6.7.3218 Windows x86, loopback only','linuxPlugin':'ELF32 verified, not executed','amxSHA256':hashlib.sha256(data).hexdigest(),'sourceSHA256':hashlib.sha256((source/'gamemodes/barviha.pwn').read_bytes()).hexdigest(),'persistentAccounts':True,'sourceEncoding':'UTF-8; prepare.py compiles Windows-1251 copy','bcrypt':{'version':VERSION,'commit':COMMIT,'archiveSHA256':ASSETS},'databaseIncluded':False,'deployed':False}
            ci_report=reports/'stage5-ci-server-validation.json'
            if ci_report.exists():
                ci=json.loads(ci_report.read_text(encoding='utf-8'))
                assert ci['status']=='PASS' and ci['binaryIdenticalAcrossPlatforms']
                assert all(row['amxSHA256']==manifest['amxSHA256'] for row in ci['results'])
                assert manifest['sourceSHA256'] in [row['rawSourceSHA256'] for row in ci['results']]
                z.write(ci_report,'validation/'+ci_report.name)
                manifest.update(runtimeTested='open.mp v1.6.7.3218 Windows x86 and Linux x86 in GitHub Actions; loopback only',linuxPlugin='ELF32 loaded and exercised by real Linux server tests',verificationRun=ci['runURL'])
                manifest.pop('pushed',None) # Packaging should not infer source publication state.
            manifest['ownerBootstrapKeyIncluded']=owner_key is not None
            if owner_key is not None:
                private_code=owner_key.read_bytes().strip()
                assert len(private_code)==48 and all(c in b'0123456789abcdef' for c in private_code)
                z.writestr('scriptfiles/owner-bootstrap.key',private_code+b'\n')
            z.writestr('build.json',json.dumps(manifest,indent=2))
        with zipfile.ZipFile(output) as z:
            assert z.testzip() is None
            assert not any(name.endswith(('.sqlite3','.db')) or name in ['server.cfg','config.json'] for name in z.namelist())
    print(output,hashlib.sha256(output.read_bytes()).hexdigest())

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--amx',type=Path,required=True);p.add_argument('--output',type=Path,required=True)
    p.add_argument('--owner-key-file',type=Path,help='Private local delivery only; omit for public artifacts')
    a=p.parse_args();package(a.amx,a.output,a.owner_key_file)
