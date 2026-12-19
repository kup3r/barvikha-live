"""Native tap-to-compose chat and Russian SA-MP text, on pinned engine sources."""
from pathlib import Path
import shutil

def patch(app: Path):
    here = Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaChatPanel.swift', app/'NativeChatPanel.swift')
    shutil.copy2(here/'NativeBarvikhaChatRouting.swift', app/'BarvikhaLauncher/NativeBarvikhaChatRouting.swift')
    shutil.copy2(here/'NativeBarvikhaChatFontSize.swift', app/'BarvikhaLauncher/NativeBarvikhaChatFontSize.swift')
    def edit(name, before, after):
        path=app/name; text=path.read_text(encoding='utf-8')
        assert text.count(before)==1, (name, before[:90])
        path.write_text(text.replace(before,after),encoding='utf-8')
    edit('BarvikhaLauncher/LauncherModel.swift','    func resetGameSettings() { fps = 60; chatLines = 8; boldGameFont = false }',
         '    func resetGameSettings() { fps = 60; chatLines = 8; boldGameFont = false; BarvikhaChatFontSize.reset() }')
    file='NativeGameViewController.swift'
    edit(file,'self?.chatFeed.isHidden = lines.isEmpty', '''self?.chatFeed.isHidden = false
            if lines.isEmpty {self?.chatFeed.text = "Нажмите здесь, чтобы написать в чат"}''')
    edit(file,'        chatFeed.isHidden = true','''        chatFeed.isHidden = false
        chatFeed.text = "Нажмите здесь, чтобы написать в чат"
        chatFeed.isUserInteractionEnabled = true
        chatFeed.accessibilityIdentifier = "barvikha.chat.feed"
        chatFeed.accessibilityLabel = "Чат. Нажмите, чтобы написать сообщение"
        chatFeed.accessibilityTraits.insert(.button)
        chatFeed.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(openChat)))''')
    edit(file,'        heldKeys.removeAll();firePressed=false\n        let panel = NativeChatPanel()', '''        guard sessionPlayable else {return}
        resetControls()
        let panel = NativeChatPanel()''')
    edit(file,'        chatFeed.backgroundColor=BarvikhaArt.panel','''        chatFeed.backgroundColor=BarvikhaArt.panel
        // Keep taps and small drags over history away from the camera surface.
        view.bringSubviewToFront(chatFeed)
        NSLayoutConstraint.activate([
            chatFeed.heightAnchor.constraint(greaterThanOrEqualToConstant:48),
            chatFeed.heightAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.heightAnchor,multiplier:0.42)])
        chat.isHidden=true;chat.isUserInteractionEnabled=false''')
    # Native HUD's text subclass has a custom draw path; use UIKit's Cyrillic font.
    path=app/file;text=path.read_text(encoding='utf-8')
    text=text.replace('chatFeed.font=BarvikhaArt.font(11,bold:chatFeed.heavy)', 'chatFeed.font = .systemFont(ofSize:11,weight:chatFeed.heavy ? .bold:.medium)')
    text=text.replace('chatFeed.font=BarvikhaArt.font(11,bold:UserDefaults.standard.bool(forKey:"boldGameFont"))', 'chatFeed.font = .systemFont(ofSize:BarvikhaChatFontSize.saved().hudPoints,weight:UserDefaults.standard.bool(forKey:"boldGameFont") ? .bold:.medium)')
    path.write_text(text,encoding='utf-8')
    # SA-MP sends bytes, not UTF-8. Our Russian server uses Windows-1251 for
    # ordinary messages, command payloads, dialogs and textdraw strings.
    for path in app.glob('NativeSAMP*.swift'):
        text=path.read_text(encoding='utf-8')
        text=text.replace('= .windows1252', '= .windows1251')
        if path.name in ['NativeSAMPClient.swift','NativeSAMPProtocol.swift']:
            text=text.replace('.windowsCP1252', '.windowsCP1251')
        if path.name=='NativeSAMPTextCodec.swift':
            text=text.replace('        if let utf8=String(data:bytes,encoding:.utf8){return utf8}\n','')
        path.write_text(text,encoding='utf-8')
