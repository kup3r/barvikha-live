"""Prepare the experimental app without changing the verified launcher sources."""
from pathlib import Path
import shutil, sys, zipfile, hashlib, urllib.request

here=Path(__file__).resolve().parent
source=here.parents[1]/'ios'
stage=here/'stage'
stage.mkdir(exist_ok=True)
for name in ['Sources','Resources']:
    shutil.copytree(source/name,stage/name,dirs_exist_ok=True)
main=stage/'Sources/BarvikhaLauncherApp.swift'
text=main.read_text(encoding='utf-8')
assert text.count('@main struct BarvikhaLauncherApp: App')==1
text=text.replace('@main struct BarvikhaLauncherApp: App','struct OriginalLauncherApp: App')
needle='    @ObservedObject var model: LauncherModel'
assert text.count(needle)==1
text=text.replace(needle,needle+'\n    var nativePlay: (() -> Bool)? = nil\n    var nativeDiagnostics: (() -> Void)? = nil')
needle='{ showFiles = true }.disabled(model.resourceBusy)'
assert text.count(needle)==1
text=text.replace(needle,'{ if nativePlay?() != true { showFiles = true } }.disabled(model.resourceBusy)')
text=text.replace('Полный кэш ещё не установлен · встроенный клиент не подключён','Встроенный клиент · подключение к выбранному серверу')
text=text.replace('Встроенный игровой движок пока не подключён. Файлы карты и кэш устанавливаются отдельно от него.','Движок встроен. «Играть» запускает выбранный сервер; свой IP и автономная проверка доступны в диагностике клиента.')
footer='caption("Параметры игры сохраняются. Встроенный движок пока не подключён.", x: x+30, y: 423, w: 590, h: 27, size: 12)'
assert text.count(footer)==1
text=text.replace(footer,'caption("Настройки сохраняются в лаунчере.", x: x+30, y: 423, w: 285, h: 27, size: 12)')
needle='            if !graphicsTab {'
assert text.count(needle)==1
text=text.replace(needle,'''            if let nativeDiagnostics {
                Button("ДИАГНОСТИКА КЛИЕНТА", action: nativeDiagnostics).buttonStyle(.plain).canvasFont("TTNorms-Bold", size: 13).foregroundStyle(.yellow).canvasFrame(width: 270, height: 27).canvasPosition(x: x+470, y: 433)
            }
'''+needle)
main.write_text(text,encoding='utf-8')

vendor=here/'vendor';vendor.mkdir(exist_ok=True)
ipa=vendor/'official-resa-1.2.3.ipa'
expected='e71c4a4a807805d3f9d34906cc8106c7dc6ee0076a6779cfa0fcfd857d7ba741'
if not ipa.exists() or hashlib.sha256(ipa.read_bytes()).hexdigest()!=expected:
    request=urllib.request.Request('https://resa-mp.com/api/download/ios/resa-ios-1.2.3-e71c4a4a8078.ipa',headers={'User-Agent':'BarvikhaCompatibilityResearch/1.0'})
    with urllib.request.urlopen(request,timeout=90)as stream,ipa.open('wb')as output:shutil.copyfileobj(stream,output)
assert hashlib.sha256(ipa.read_bytes()).hexdigest()==expected,'Wrong official IPA'
with zipfile.ZipFile(ipa)as archive:
    for name in ['bass','alloader','alyn_resa']:
        prefix=f'Payload/ReSALauncher.app/Frameworks/{name}.framework/'
        root=vendor/'Frameworks'/(name+'.framework');root.mkdir(parents=True,exist_ok=True)
        for entry in archive.infolist():
            if not entry.filename.startswith(prefix) or entry.is_dir():continue
            destination=(root/entry.filename[len(prefix):]).resolve()
            assert destination.is_relative_to(root.resolve())
            destination.parent.mkdir(parents=True,exist_ok=True)
            destination.write_bytes(archive.read(entry))
print('Experimental launcher sources and original device frameworks prepared')
