"""Preserve actual server chat colours in HUD and native keyboard history."""
from pathlib import Path
import shutil


def patch(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaChatStyle.swift',app/'BarvikhaLauncher/NativeBarvikhaChatStyle.swift')
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:80]);p.write_text(s.replace(before,after),encoding='utf-8')
    edit('NativeSAMPClient.swift','    var onChat:((String)->Void)?','    var onChat:((String)->Void)?\n    var onChatColored:((String,UInt32)->Void)?')
    edit('NativeSAMPClient.swift','_=try r.integer(4);let count=Int(try r.integer(4));guard count<=4096','let chatColor=try r.integer(4);let count=Int(try r.integer(4));guard count<=4096')
    edit('NativeSAMPClient.swift','else if !consumeBarvikhaName(line) {onChat?(line)}','else if !consumeBarvikhaName(line) {if let onChatColored {onChatColored(line,chatColor)}else{onChat?(line)}}')
    edit('NativeSAMPWorldConnection.swift','        client.onChat = { [weak self]in self?.onEvent?(["t":"chat","text":$0]) }','''        client.onChat = { [weak self]in self?.onEvent?(["t":"chat","text":$0]) }
        client.onChatColored = { [weak self] line,color in self?.onEvent?(["t":"chat","text":BarvikhaChatStyle.serverLine(line,rgba:color)]) }''')
    edit('NativeGameViewController.swift','self?.chatFeed.text = lines.suffix(max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))).joined(separator: "\\n")',
         '''if let self {
                let count=max(8,min(16,UserDefaults.standard.integer(forKey:"chatLines")))
                self.chatFeed.attributedText=BarvikhaChatStyle.attributed(Array(lines.suffix(count)),font:self.chatFeed.font)
            }''')
