"""Restart the owner LAN cache transfer without a console or duplicate server."""
from pathlib import Path
import argparse,json,subprocess,sys,urllib.request

def main():
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--bind',required=True)
    p.add_argument('--port',type=int,default=18084);a=p.parse_args()
    root=a.root.resolve(strict=True);expected=json.loads((root/'cpu-validation.json').read_text())['verifiedContentID']
    base='http://'+a.bind+':'+str(a.port)
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(base,timeout=2) as response:status=json.load(response)
        if status.get('status')=='ready' and status.get('contentID')==expected:return
        raise RuntimeError('Порт занят другим источником файлов. Закройте его или измените порт.')
    except urllib.error.URLError:pass
    folder=root.parent
    with (folder/'barvikha-cache-server.log').open('w') as output,(folder/'barvikha-cache-server.err').open('w') as errors:
        process=subprocess.Popen([sys.executable,'-u',str(Path(__file__).with_name('serve_prepared_cache.py')),
            '--root',str(root),'--bind',a.bind,'--port',str(a.port)],cwd=folder,stdout=output,stderr=errors,
            creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    (folder/'barvikha-cache-server.pid').write_text(str(process.pid))

if __name__=='__main__':
    try:main()
    except Exception as error:
        if sys.platform=='win32':
            import ctypes
            ctypes.windll.user32.MessageBoxW(None,str(error),'Кэш Барвихи',0x10)
        else:raise
