"""Render the actual launcher and verify the nine-card server selection flow."""
from pathlib import Path
import subprocess, time, json, re, struct
import xml.etree.ElementTree as ET

out=Path('preview-output');out.mkdir(exist_ok=True)
def adb(*args, timeout=90):
    result=subprocess.run(['adb',*args],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=timeout,check=True)
    return result.stdout.decode('utf-8',errors='replace')
def tree():
    # uiautomator can return exit 0 after an idle timeout, leaving an old XML.
    # Never consume that stale file. Busy transfers are observed through the
    # committed receipt, not the continuously changing accessibility hierarchy.
    for attempt in range(3):
        adb('shell','rm','-f','/sdcard/window.xml')
        result=adb('shell','uiautomator','dump','/sdcard/window.xml',timeout=35)
        if 'ERROR' not in result:
            try:return ET.fromstring(adb('shell','cat','/sdcard/window.xml'))
            except (ET.ParseError,subprocess.CalledProcessError):pass
        time.sleep(1)
    raise AssertionError('Unable to obtain a fresh accessibility snapshot')

def capture(name, xml=True):
    result=subprocess.run(['adb','exec-out','screencap','-p'],stdout=subprocess.PIPE,check=True,timeout=30)
    (out/(name+'.png')).write_bytes(result.stdout)
    if not xml:return None
    current=tree()
    ET.ElementTree(current).write(out/(name+'.xml'),encoding='utf-8')
    return current
def tap(root,label):
    for node in root.iter('node'):
        if node.get('content-desc','').casefold()==label.casefold() or node.get('text','').casefold()==label.casefold():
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
assert any(n.get('content-desc')=='Играть' for n in root.iter('node')), 'Play button missing'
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




def click(label):
    current=tree()
    for attempt in range(8):
        if tap(current,label):
            time.sleep(0.7);return
        time.sleep(1);current=tree()
    if True:
        ET.ElementTree(current).write(out/'failure.xml',encoding='utf-8')
        capture('failure')
        raise AssertionError('Missing control: '+label)
    time.sleep(0.7)

click('ic_settings_enabled');capture('04-settings-client')
click('Вкладка Графика');click('FPS 90');current=capture('05-settings-graphics')
assert any(n.get('content-desc')=='FPS 90' and n.get('selected')=='true' for n in current.iter('node'))
click('Закрыть настройки');click('ic_settings_enabled');click('Вкладка Графика')
assert any(n.get('content-desc')=='FPS 90' and n.get('selected')=='true' for n in tree().iter('node'))
click('FPS 60');click('Закрыть настройки')
click('donate_enabled');capture('06-store');click('К оплате');click('Понятно');click('Закрыть магазин')
click('ЕЩЁ НОВОСТИ');capture('07-more-news');click('Архив новостей 4');capture('08-news-detail');click('Закрыть статью');click('Закрыть новости')
click('Играть');capture('09-game-files')
result=json.loads((out/'result.json').read_text())
result.update({'settings_tabs':True,'fps_persisted':True,'store_no_payment':True,'news_archive':True,'native_client_embedded':False})
if '--install-cache' in __import__('sys').argv:
    (out/'storage-before-install.txt').write_text(adb('shell','df','-k','/data'),encoding='utf-8')
    def active_cache():
        prefs=ET.fromstring(adb('shell','run-as','com.barvikha.revival','cat','shared_prefs/launcher.xml'))
        return next((n.text for n in prefs if n.get('name')=='activeCache'),None)
    def staging_exists():
        return ('staging-' in adb('shell','run-as','com.barvikha.revival','ls','files') or 'game-cache.zip' in adb('shell','run-as','com.barvikha.revival','ls','cache'))
    click('Установить полный кэш');capture('10-game-download',xml=False)
    started=time.time();deadline=started+1500
    while time.time()<deadline:
        if active_cache():break
        if not staging_exists() and time.time()-started>20:
            (out/'install-logcat.txt').write_text(adb('logcat','-d','-t','2500'),encoding='utf-8')
            failed=capture('install-failure')
            (out/'install-logcat.txt').write_text(adb('logcat','-d','-t','2500'),encoding='utf-8')
            raise AssertionError('Installation failed: '+str([n.get('text')for n in failed.iter('node')if 'Ошибка' in n.get('text','')]))
        time.sleep(3)
    else:raise AssertionError('Complete cache install timed out')
    click('Играть')
    assert any(n.get('content-desc')=='Проверить файлы' for n in tree().iter('node')), 'Installation receipt missing from UI'
    click('Проверить файлы')
    def wait_verified():
        deadline=time.time()+300
        while time.time()<deadline:
            current=tree()
            if any('Проверено: 545' in n.get('text','') for n in current.iter('node')):return
            time.sleep(2)
        raise AssertionError('File verification did not finish')
    wait_verified();capture('11-game-files-verified')
    active=active_cache()
    assert re.fullmatch(r'cache-[0-9a-f-]+',active)
    entries=adb('shell','run-as','com.barvikha.revival','find','files/'+active,'-type','f').splitlines()
    assert len(entries)==546, f'Expected 545 game files plus receipt, got {len(entries)}'
    click('Переустановить полный кэш')
    assert staging_exists(), 'Reinstall did not start; inspect free storage'
    # During progress, tap controls at their previously observed screen bounds;
    # asking uiautomator to wait for idle here is unreliable by design.
    assert tap(ET.parse(out/'01-main.xml').getroot(),'ic_settings_enabled')
    time.sleep(1)
    assert tap(ET.parse(out/'04-settings-client.xml').getroot(),'Переустановить игру')
    time.sleep(1)
    # The cancel command occupies the left part of the same primary-action row.
    prior=ET.parse(out/'09-game-files.xml').getroot()
    install=next(n for n in prior.iter('node')if n.get('content-desc')=='Установить полный кэш')
    bounds=list(map(int,re.findall(r'\d+',install.get('bounds',''))))
    adb('shell','input','tap',str(bounds[0]+(bounds[2]-bounds[0])//4),str((bounds[1]+bounds[3])//2))
    deadline=time.time()+90
    while time.time()<deadline:
        if not staging_exists():break
        time.sleep(2)
    else:raise AssertionError('Cancellation did not finish')
    cancelled=capture('cancelled-reinstall')
    assert any('Загрузка отменена' in n.get('text','') for n in cancelled.iter('node')), 'Cancellation was not acknowledged'
    assert active_cache()==active, 'Cancellation replaced the active installation'
    click('Проверить файлы');wait_verified();capture('12-cancel-preserved-files')
    result.update({'full_cache_files_installed':545,'files_verified':545,'cancel_preserved_active_installation':True})
(out/'result.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
