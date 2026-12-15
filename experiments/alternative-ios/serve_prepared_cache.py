"""Read-only owner LAN transfer. Only the indexed prepared manifest/blobs exist.

No directory listing, uploads, arbitrary file access, server credentials or game
account API. The installed iPhone keeps these verified resources after transfer.
"""
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import argparse,hashlib,json,re,sys
from urllib.parse import urlsplit

REQUIRED={'game/world/index.json','game/native/models/index.json','game/native/vehicles.physics.json',
    'game/native/foot-animation.json','game/native/models/animations.clips.bin','game/native/weapons.json',
    'game/native/seating.json','game/native/riders.json'}

def catalog(root):
    resources=[];files={}
    for path in sorted(root.rglob('*')):
        if not path.is_file():continue
        relative=path.relative_to(root).as_posix()
        if not relative.startswith(('game/native/','game/world/','tools/map/')):continue
        if not re.fullmatch(r'[A-Za-z0-9_./-]+',relative):raise ValueError('Resource path')
        if relative.startswith('game/world/') and (path.name.startswith('anim.') or path.name in ['pedanims.bin','anims.json','conversion-report.json']):continue
        if path.suffix not in ['.json','.png','.webp','.bin']:continue
        size=path.stat().st_size
        if not 0<size<=2147483648:raise ValueError('Resource size')
        with path.open('rb') as stream:digest=hashlib.file_digest(stream,'sha256').hexdigest()
        item=dict(path=relative,bytes=size,sha256=digest,required=True);resources.append(item);files[digest]=path
    if not REQUIRED.issubset({r['path'] for r in resources}):raise ValueError('Native graph is not complete')
    # Use the exact Swift manifest identity, including NUL then literal 1.
    stamp=hashlib.sha256(b'zgta-prepared-v1\n')
    for item in resources:
        stamp.update((item['path']+'\0'+str(item['bytes'])+'\0'+item['sha256']+'\0'+'1\n').encode())
    manifest=dict(schema=1,profile='zgta-prepared-v1',contentID=stamp.hexdigest(),resources=resources)
    raw=(json.dumps(manifest,separators=(',',':'))+'\n').encode()
    return manifest,raw,files

def package(root):
    verdict=json.loads((root/'cpu-validation.json').read_text())
    if verdict.get('status')!='PASS':raise ValueError('CPU cache validation must pass before serving')
    manifest,raw,files=catalog(root)
    if verdict.get('verifiedContentID')!=manifest['contentID']:raise ValueError('Cache changed after validation; verify it again')
    (root/'zgta-resources.json').write_bytes(raw)
    return manifest,raw,files

def serve(root,bind,port):
    manifest,raw,files=package(root)
    class Handler(BaseHTTPRequestHandler):
        server_version='BarvikhaCache/1.0'
        def do_HEAD(self):self.send(False)
        def do_GET(self):self.send(True)
        def log_message(self,format,*args):
            if len(args)<2 or str(args[1])!='200':sys.stderr.write(format%args+'\n')
        def send(self,body):
            path=urlsplit(self.path).path;data=None;file=None
            if path=='/game/native/resource-manifest.json':data=raw
            elif path=='/':data=json.dumps(dict(status='ready',files=len(manifest['resources']),bytes=sum(r['bytes'] for r in manifest['resources']),contentID=manifest['contentID'])).encode()
            elif re.fullmatch('/game/native/resource-blobs/[a-f0-9]{64}',path):file=files.get(path.rsplit('/',1)[-1])
            if data is None and file is None:self.send_error(404);return
            try:
                source=file.open('rb') if file else None
            except OSError:self.send_error(503);return
            self.send_response(200);self.send_header('Content-Length',str(len(data) if data is not None else file.stat().st_size))
            self.send_header('Content-Type','application/json' if data is not None else 'application/octet-stream')
            self.send_header('Cache-Control','no-store' if data is not None else 'public,max-age=86400,immutable');self.end_headers()
            try:
                if body:
                    if data is not None:self.wfile.write(data)
                    else:
                        while block:=source.read(1024*1024):self.wfile.write(block)
            except (BrokenPipeError,ConnectionResetError):pass
            finally:
                if source:source.close()
    server=ThreadingHTTPServer((bind,port),Handler)
    print(json.dumps(dict(status='ready',files=len(manifest['resources']),bytes=sum(r['bytes'] for r in manifest['resources']),contentID=manifest['contentID'])),flush=True)
    server.serve_forever()

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--root',type=Path,required=True);p.add_argument('--bind',required=True)
    p.add_argument('--port',type=int,default=18084);a=p.parse_args()
    if not 1024<=a.port<=65535:raise SystemExit('Choose an unprivileged LAN port')
    serve(a.root.resolve(strict=True),a.bind,a.port)
