"""Pinned official open.mp runtime and pinned MIT samp-bcrypt plugin.

python server/prepare.py --runtime C:/path/to/private-runtime
Compile on Windows/Linux; export the AMX with make_package.py for a game host.
"""
from pathlib import Path
import argparse,hashlib,urllib.request,zipfile,tarfile,shutil,subprocess,json,secrets,os

VERSION='v1.6.7.3218'
ASSETS={'windows':('open.mp-win-x86.zip','db44b6cedc78e79fa4c7470ec81186ad9e880ad34529ae78fddfea70ec603223'),
        'linux':('open.mp-linux-x86.tar.gz','0f7bfe70bb68ea780fe24a910b69412046e53d10feb65a9d4a9de8ff1f7f1329')}

def prepare(root:Path,port:int,platform=None):
    platform=platform or ('windows' if os.name=='nt' else 'linux')
    asset,digest=ASSETS[platform]
    source=Path(__file__).resolve().parent
    root=root.resolve();root.mkdir(parents=True,exist_ok=True)
    archive=root.parent/asset
    if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest()!=digest:
        req=urllib.request.Request(f'https://github.com/openmultiplayer/open.mp/releases/download/{VERSION}/{asset}',headers={'User-Agent':'BarvikhaServerFoundation/0.1'})
        with urllib.request.urlopen(req,timeout=90) as stream,archive.open('wb') as out:shutil.copyfileobj(stream,out)
    assert hashlib.sha256(archive.read_bytes()).hexdigest()==digest
    if platform=='windows':
        with zipfile.ZipFile(archive) as z:
            for item in z.infolist():
                if not (root/item.filename).resolve().is_relative_to(root):raise ValueError('Unsafe runtime archive path')
            z.extractall(root)
    else:
        with tarfile.open(archive) as z:
            for item in z.getmembers():
                target=(root/item.name).resolve()
                if not target.is_relative_to(root):raise ValueError('Unsafe runtime archive path')
                if item.issym() and not (target.parent/item.linkname).resolve().is_relative_to(root):raise ValueError('Unsafe archive symlink')
                if item.islnk() and not (root/item.linkname).resolve().is_relative_to(root):raise ValueError('Unsafe archive link')
            z.extractall(root)
    root=next(root.rglob('omp-server.exe' if platform=='windows' else 'omp-server')).parent
    from bcrypt_dependency import install as install_bcrypt
    install_bcrypt(root,root.parent/'bcrypt-cache',platform)
    compiler=next(root.rglob('pawncc.exe' if platform=='windows' else 'pawncc'))
    includes=compiler.parent/'include'
    (root/'gamemodes').mkdir(exist_ok=True)
    (root/'scriptfiles/bv_names').mkdir(parents=True,exist_ok=True)
    pawn=root/'gamemodes/barviha.pwn'
    pawn.write_bytes((source/'gamemodes/barviha.pwn').read_text(encoding='utf-8').encode('cp1251'))
    chat_includes=root/'barvikha-includes';chat_includes.mkdir(exist_ok=True)
    for inc in (source/'include').glob('*.inc'):
        (chat_includes/inc.name).write_bytes(inc.read_text(encoding='utf-8').encode('cp1251'))
    # A source path with no private machine names is used in compiler debug data.
    subprocess.run([str(compiler),str(pawn),'-i'+str(includes),'-i'+str(chat_includes),'-o'+str(pawn.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
    (root/'filterscripts').mkdir(exist_ok=True)
    bridge=root/'filterscripts/bv_console.pwn'
    bridge.write_bytes((source/'filterscripts/bv_console.pwn').read_text(encoding='utf-8').encode('cp1251'))
    subprocess.run([str(compiler),str(bridge),'-i'+str(includes),'-o'+str(bridge.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
    config=json.loads((root/'config.json').read_text())
    config.update(name='Barvikha Live | Foundation',language='Russian',max_players=50,announce=False)
    config['pawn']['main_scripts']=['barviha 1'];config['pawn']['side_scripts']=['filterscripts/bv_console'];config['pawn']['legacy_plugins']=['samp_bcrypt']
    config['network']['port']=port;config['network']['bind']='127.0.0.1'
    config['rcon']['enable']=False;config['rcon']['password']=secrets.token_urlsafe(30)
    (root/'config.json').write_text(json.dumps(config,indent=2),encoding='utf-8')
    return root

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--port',type=int,default=5125)
    p.add_argument('--platform',choices=['windows','linux'])
    a=p.parse_args();assert 1<=a.port<=65535
    print('Prepared',prepare(a.runtime,a.port,a.platform))
