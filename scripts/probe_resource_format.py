"""Observe the official client's unauthenticated resource-download UI.

Disposable emulator only. No account, online login, app modification, attestation
patch or access-control bypass. Only small game-file format headers are exported.
"""
from pathlib import Path
import json, re, subprocess, time, struct, hashlib, zlib
import xml.etree.ElementTree as ET

out=Path('resource-probe-output');out.mkdir(exist_ok=True)
def adb(*args,timeout=90):
    return subprocess.run(['adb',*args],check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=timeout).stdout
def capture(name):
    (out/(name+'.png')).write_bytes(adb('exec-out','screencap','-p'))
    adb('shell','rm','-f','/sdcard/resource-window.xml')
    result=adb('shell','uiautomator','dump','/sdcard/resource-window.xml',timeout=35)
    if b'ERROR'in result:return None
    try:
        data=adb('shell','cat','/sdcard/resource-window.xml')
        (out/(name+'.xml')).write_bytes(data)
        return ET.fromstring(data)
    except (subprocess.CalledProcessError,ET.ParseError):return None
def texts(root):
    return [n.get('text','')or n.get('content-desc','')for n in root.iter('node')]if root is not None else[]
def tap(root,labels):
    if root is None:return False
    for n in root.iter('node'):
        label=(n.get('text','')or n.get('content-desc','')).split('\n')[0].strip().casefold()
        if label in labels:
            b=list(map(int,re.findall(r'\d+',n.get('bounds',''))))
            if len(b)==4 and b[2]>b[0]and b[3]>b[1]:
                adb('shell','input','tap',str((b[0]+b[2])//2),str((b[1]+b[3])//2));return True
    return False
adb('wait-for-device');adb('root');adb('wait-for-device')
adb('install','-r','resa.apk',timeout=180)
adb('shell','am','start','-W','-n','com.alyn.resamp/.MainActivity');time.sleep(15)
root=capture('01-first-launch')
for i in range(8):
    visible=texts(root)
    if tap(root,{'got it','don’t allow',"don't allow",'deny','close app'}):pass
    elif any('To use ReSA Multiplayer you must agree'in s for s in visible):
        if not tap(root,{'continue'}):break
    elif any('account required'in s.casefold()for s in visible):
        if not tap(root,{'close'}):break
    else:break
    time.sleep(3);root=capture(f'02-first-use-{i}')
download=False
for i in range(5):
    if any('account required'in s.casefold()for s in texts(root)):break
    if tap(root,{'download','download game files','get game files','скачать','загрузить'}):
        download=True;time.sleep(5);root=capture(f'03-download-{i}');break
    itinerary=[{'files','файлы'},{'game files','файлы игры'},{'play','играть'},{'play offline','offline','офлайн'},{'game files','файлы игры'}]
    if not tap(root,itinerary[i]):break
    time.sleep(3);root=capture(f'03-resource-card-{i}')
found=[];deadline=time.time()+(900 if download else 1)
while time.time()<deadline:
    listing=[]
    for location in ['/data/user/0/com.alyn.resamp','/storage/emulated/0']:
        try:listing+=adb('shell','find',location,'-type','f').decode('utf-8',errors='replace').splitlines()
        except subprocess.CalledProcessError:pass
    found=[p for p in listing if re.search(r'/textures/(game|interiors|multiplayer|menu|mobile|player|txd)\.bin$',p)]
    if len(found)>=7:break
    time.sleep(10)
root=capture('04-final-state')
report={'download_control_used':download,'account_created':False,'online_game_requested':False,'resources':[],'visible_text':texts(root)}
game_roots={p.rsplit('/textures/',1)[0]for p in found}
resource_paths=set(found)
game_listing=[]
for game_root in game_roots:
    paths=adb('shell','find',game_root,'-type','f').decode('utf-8',errors='replace').splitlines()
    game_listing += [p.removeprefix(game_root+'/')for p in paths]
    resource_paths.update(p for p in paths if p.endswith('.bin'))
report['game_files']=sorted(set(game_listing))
def read_range(path,offset,count):
    # Some Android adbd builds merge dd's stderr statistics into exec-out.
    # Read only the requested binary range before computing a checksum.
    data=adb('exec-out','dd','if='+path,'bs=1','skip='+str(offset),'count='+str(count))
    if len(data)<count:raise ValueError('Short resource read')
    return data[:count]
for path in sorted(resource_paths):
    size=int(adb('shell','stat','-c','%s',path).strip())
    if size<32:continue
    header=adb('exec-out','head','-c','256',path)
    if header[:4]not in [b'RSC1',b'RSGD']:continue
    relative=next((path.removeprefix(r+'/')for r in game_roots if path.startswith(r+'/')),path)
    record={'file':relative,'bytes':size,'first256Hex':header.hex()}
    if header[:4]==b'RSC1':
        fields=struct.unpack('<16I',header[:64])
        assert fields[2]==64 and fields[3]==size
        text=read_range(path,fields[6],fields[7]);toc=read_range(path,fields[9],fields[10])
        record.update({'headerWords':list(fields),'textCRC32':zlib.crc32(text)&0xffffffff,'tocCRC32':zlib.crc32(toc)&0xffffffff,
                       'dataFirst64Hex':read_range(path,fields[12],64).hex(),'thumbnailFirst64Hex':read_range(path,fields[14],64).hex()})
        assert record['textCRC32']==fields[8] and record['tocCRC32']==fields[11], 'RSC1 checksum interpretation rejected'
    else:
        magic,version,flags,count,index_bytes,payload_offset,total=struct.unpack('<4sHHIIQQ',header[:32])
        record.update({'version':version,'flags':flags,'entries':count,'indexBytes':index_bytes,'payloadOffset':payload_offset,'declaredBytes':total})
        if index_bytes<=2*1024*1024:
            index=read_range(path,64,index_bytes)
            record['indexSHA256']=hashlib.sha256(index).hexdigest()
            record['afterIndex32Hex']=read_range(path,64+index_bytes,32).hex()
            try:
                value=json.loads(index)
                record['indexType']=type(value).__name__
                record['indexSample']=value[:3]if isinstance(value,list)else {k:(v[:3]if isinstance(v,list)else v)for k,v in value.items()}
            except (ValueError,UnicodeDecodeError):record['indexFirst256Hex']=index[:256].hex()
    report['resources'].append(record)
(out/'resource-format.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
print('Official resource headers observed:',len(report['resources']),flush=True)
