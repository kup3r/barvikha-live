"""Preserve actual server chat colours in HUD and native keyboard history."""
from pathlib import Path
import shutil


def patch(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaChatStyle.swift',app/'BarvikhaLauncher/NativeBarvikhaChatStyle.swift')
    store=app/'NativeResourceStore.swift'
    store.write_text(store.read_text(encoding='utf-8')+'\n'+(here/'NativeBundledExpansion.inc.swift').read_text(encoding='utf-8'),encoding='utf-8')
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:80]);p.write_text(s.replace(before,after),encoding='utf-8')
    edit('NativeSAMPClient.swift','    var onChat:((String)->Void)?','    var onChat:((String)->Void)?\n    var onChatColored:((String,UInt32)->Void)?')
    edit('NativeSAMPClient.swift','    private var barvikhaUIAnnounced=false','    private var barvikhaUIAnnounced=false\n    var barvikhaModelProfile=0')
    edit('NativeSAMPClient.swift','barvikhaUIAnnounced=true;sendChat("/bvui2")','barvikhaUIAnnounced=true;sendChat("/bvui2");if barvikhaModelProfile==4 {sendChat("/bvprofile 4")}')
    edit('NativeSAMPClient.swift','_=try r.integer(4);let count=Int(try r.integer(4));guard count<=4096','let chatColor=try r.integer(4);let count=Int(try r.integer(4));guard count<=4096')
    edit('NativeSAMPClient.swift','else if !consumeBarvikhaName(line) {onChat?(line)}','else if !consumeBarvikhaName(line) {if let onChatColored {onChatColored(line,chatColor)}else{onChat?(line)}}')
    edit('NativeSAMPWorldConnection.swift','        client.onChat = { [weak self]in self?.onEvent?(["t":"chat","text":$0]) }','''        client.onChat = { [weak self]in self?.onEvent?(["t":"chat","text":$0]) }
        client.onChatColored = { [weak self] line,color in self?.onEvent?(["t":"chat","text":BarvikhaChatStyle.serverLine(line,rgba:color)]) }
        if let spec=BarvikhaBundledExpansion.bundled,NativeResourceStore.shared.snapshot.hasPlayableInstallation,NativeResourceStore.shared.snapshot.installedContentID==spec.contentID {client.barvikhaModelProfile=4}''')
    control='NativeGameViewController.swift'
    edit(control,'    private let chatFeed = NativeHUDTextLabel()','''    private let chatFeed = BarvikhaHUDChatFeed(frame:.zero,textContainer:nil)
    private let barvikhaChatRecents=BarvikhaChatRecents()''')
    edit(control,'        chatFeed.lineBreakMode = .byTruncatingTail\n','')
    edit(control,'        panel.onSend = { [weak self] line in self?.network.sendChat(line) }','''        panel.recents=barvikhaChatRecents
        let legacy=(network.legacy as? NativeSAMPWorldConnection)?.client
        let generation=legacy?.gameplayGeneration
        panel.onSend = { [weak self,weak legacy] line in
            guard let self,self.sessionPlayable else{return false}
            if let generation {
                guard let legacy,(self.network.legacy as? NativeSAMPWorldConnection)?.client === legacy,
                      legacy.gameplayGeneration==generation,legacy.state == .spawned,!legacy.spectating else{return false}
            }
            self.network.sendChat(line)
            return true
        }''')
    network=app/'NativeMultiplayerClient.swift'
    source=network.read_text(encoding='utf-8')
    assert source.count('chatMessages.suffix(50)')==3
    network.write_text(source.replace('chatMessages.suffix(50)','chatMessages.suffix(BarvikhaChatScrollback.limit)'),encoding='utf-8')
    edit(control,r'self?.chatFeed.text = lines.suffix(max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))).joined(separator: "\n")',
         'if lines.isEmpty {self?.barvikhaChatRecents.clear()}\n            self?.updateBarvikhaChatFeed(lines)')
    edit(control,'            self?.chatFeed.isHidden = false\n            if lines.isEmpty {self?.chatFeed.text = "Нажмите здесь, чтобы написать в чат"}\n','')
    edit(control,'        chatFeed.heavy = UserDefaults.standard.bool(forKey:"boldGameFont");chatFeed.font = .systemFont(ofSize:11,weight:chatFeed.heavy ? .bold:.medium)',
         '        updateBarvikhaChatFeed(network.chatMessages)')
    edit(control,'        let panel = NativeChatPanel()','''        let panel = NativeChatPanel()
        panel.onFontSizeChanged = {[weak self] in
            guard let self else{return}
            self.updateBarvikhaChatFeed(self.network.chatMessages)
        }''')
    edit(control,'    @objc private func openChat() {','''    private func updateBarvikhaChatFeed(_ lines:[String]) {
        let count=max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))
        chatFeed.heavy=UserDefaults.standard.bool(forKey:"boldGameFont")
        let font=UIFont.systemFont(ofSize:BarvikhaChatFontSize.saved().hudPoints,weight:chatFeed.heavy ? .bold:.medium)
        chatFeed.font=font;chatFeed.numberOfLines=count
        chatFeed.show(BarvikhaChatStyle.attributed(lines.isEmpty ? ["Нажмите здесь, чтобы написать в чат"]:Array(lines.suffix(count)),font:font))
        chatFeed.isHidden=false
    }
    @objc private func openChat() {''')
