"""Pinned official open.mp runtime, no third-party server plugins.

python server/prepare.py --runtime C:/path/to/private-runtime
Compile on Windows; export the AMX with make_package.py for a game host.
"""
from pathlib import Path
import argparse,hashlib,urllib.request,zipfile,shutil,subprocess,json,secrets

VERSION='v1.6.7.3218'
ASSET='open.mp-win-x86.zip'
SHA256='db44b6cedc78e79fa4c7470ec81186ad9e880ad34529ae78fddfea70ec603223'

def prepare(root:Path,port:int):
    source=Path(__file__).resolve().parent
    root=root.resolve();root.mkdir(parents=True,exist_ok=True)
    archive=root.parent/ASSET
    if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest()!=SHA256:
        req=urllib.request.Request(f'https://github.com/openmultiplayer/open.mp/releases/download/{VERSION}/{ASSET}',headers={'User-Agent':'BarvikhaServerFoundation/0.1'})
        with urllib.request.urlopen(req,timeout=90) as stream,archive.open('wb') as out:shutil.copyfileobj(stream,out)
    assert hashlib.sha256(archive.read_bytes()).hexdigest()==SHA256
    with zipfile.ZipFile(archive) as z:
        for item in z.infolist():
            target=(root/item.filename).resolve()
            if not target.is_relative_to(root):raise ValueError('Unsafe runtime archive path')
        z.extractall(root)
    root=next(root.rglob('omp-server.exe')).parent
    compiler=next(root.rglob('pawncc.exe'))
    includes=compiler.parent/'include'
    (root/'gamemodes').mkdir(exist_ok=True)
    pawn=root/'gamemodes/barvikha.pwn';shutil.copy2(source/'gamemodes/barvikha.pwn',pawn)
    # A source path with no private machine names is used in compiler debug data.
    subprocess.run([str(compiler),str(pawn),'-i'+str(includes),'-o'+str(pawn.with_suffix('.amx')),'-d0'],cwd=compiler.parent,check=True)
    config=json.loads((root/'config.json').read_text())
    config.update(name='Barvikha Live | Foundation',language='Russian',max_players=50,announce=False)
    config['pawn']['main_scripts']=['barvikha 1'];config['pawn']['side_scripts']=[];config['pawn']['legacy_plugins']=[]
    config['network']['port']=port;config['network']['bind']='127.0.0.1'
    config['rcon']['enable']=False;config['rcon']['password']=secrets.token_urlsafe(30)
    (root/'config.json').write_text(json.dumps(config,indent=2),encoding='utf-8')
    return root

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--runtime',type=Path,required=True);p.add_argument('--port',type=int,default=5125)
    a=p.parse_args();assert 1<=a.port<=65535
    print('Prepared',prepare(a.runtime,a.port))
