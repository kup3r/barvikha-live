"""Render the actual launcher and verify the nine-card server selection flow."""
from pathlib import Path
import subprocess, time, json, re, struct
import xml.etree.ElementTree as ET

out=Path('preview-output');out.mkdir(exist_ok=True)
def adb(*args, timeout=90):
    result=subprocess.run(['adb',*args],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=timeout,check=True)
    return result.stdout.decode('utf-8',errors='replace')
def capture(name):
    result=subprocess.run(['adb','exec-out','screencap','-p'],stdout=subprocess.PIPE,check=True,timeout=30)
    (out/(name+'.png')).write_bytes(result.stdout)
    adb('shell','uiautomator','dump','/sdcard/window.xml',timeout=35)
    adb('pull','/sdcard/window.xml',str(out/(name+'.xml')))
    return ET.parse(out/(name+'.xml')).getroot()
def tap(root,label):
    for node in root.iter('node'):
        if node.get('content-desc')==label or node.get('text')==label:
            b=list(map(int,re.findall(r'\d+',node.get('bounds',''))))
            if len(b)==4 and b[2]>b[0] and b[3]>b[1]:
                adb('shell','input','tap',str((b[0]+b[2])//2),str((b[1]+b[3])//2));return True
    return False
adb('wait-for-device')
adb('install','-r','android/app/build/outputs/apk/debug/app-debug.apk')
adb('logcat','-c')
adb('shell','am','start','-W','-n','com.barvikha.revival/.MainActivity')
time.sleep(5)
(out/'startup-logcat.txt').write_text(adb('logcat','-d','-t','1500'),encoding='utf-8')
root=capture('01-main')
for _ in range(3):
    if any("Pixel Launcher isn't responding" in n.get('text','') for n in root.iter('node')):
        assert tap(root,'Close app')
        adb('shell','am','start','-W','-n','com.barvikha.revival/.MainActivity')
    elif any(n.get('text')=='Viewing full screen' for n in root.iter('node')):
        assert tap(root,'Got it')
    else:
        break
    time.sleep(3);root=capture('01-main')
assert any(n.get('content-desc')=='Играть через ReSA' for n in root.iter('node')), 'Play button missing'
assert tap(root,'Выбор сервера'), 'Server picker trigger missing'
time.sleep(2)
root=capture('02-servers')
cards=[n for n in root.iter('node') if n.get('content-desc','').startswith('Сервер ')]
assert len(cards)==9, f'Expected 9 cards, got {len(cards)}'
width,height=struct.unpack_from('>II',(out/'02-servers.png').read_bytes(),16)
assert width>height, 'Launcher is not landscape'
for card in cards:
    x1,y1,x2,y2=map(int,re.findall(r'\d+',card.get('bounds','')))
    assert 0<=x1<x2<=width and 0<=y1<y2<=height, 'Server card clipped'
assert tap(root,'Сервер 6 Измайловская')
time.sleep(2)
root=capture('03-selected')
assert any('ИЗМАЙЛОВСКАЯ' in n.get('text','') for n in root.iter('node')), 'Selection did not update the main screen'
(out/'result.json').write_text(json.dumps({'landscape':True,'server_cards':9,'cards_inside_viewport':True,'selection_updated':True,'screenshot_size':[width,height]},indent=2),encoding='utf-8')
