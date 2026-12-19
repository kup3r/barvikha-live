"""Execute our routing plus the patched engine's real sendChat and wire codec."""
from pathlib import Path
import argparse,subprocess,json,uuid
from check_mobile_core import method

def run(engine,output):
    output=output.resolve();output.mkdir(parents=True,exist_ok=True)
    app=engine/'ios/App';here=Path(__file__).resolve().parent
    sources=[]
    for name,path in [('Routing',here/'NativeBarvikhaChatRouting.swift'),('Protocol',app/'NativeSAMPProtocol.swift'),('TextCodec',app/'NativeSAMPTextCodec.swift')]:
        target=output/(name+'.swift');target.write_text(path.read_text(encoding='utf-8'),encoding='utf-8');sources.append(str(target))
    actual=method((app/'NativeSAMPClient.swift').read_text(encoding='utf-8'),'    func sendChat(')
    main='''import Foundation
final class WireCapture {
 var joined=true
 var sent:[(Int,Data)]=[]
 func sendRPC(_ id:Int,_ writer:NativeSAMPProtocol.Writer)->Bool {sent.append((id,writer.data));return true}
'''+actual+'''
}
var checks=0
func check(_ value:Bool,_ label:String) {precondition(value,label);checks+=1}
func rejected(_ text:String,_ channel:BarvikhaChatChannel = .ordinary) {
 do {_ = try BarvikhaChatRouting.wireText(text,channel:channel);preconditionFailure("Accepted invalid input")}
 catch {checks+=1}
}
let sender=WireCapture()
for channel in BarvikhaChatChannel.allCases {
 let text=try BarvikhaChatRouting.wireText(" Привет, Барвиха! ",channel:channel)
 check(text==channel.prefix+"Привет, Барвиха!","channel prefix")
 sender.sendChat(text)
 let packet=sender.sent.last!;var reader=try NativeSAMPProtocol.Reader(packet.1)
 if channel == .ordinary {
  check(packet.0==101,"ordinary RPC")
  check(try reader.text8()==text,"ordinary CP1251 wire round trip")
 } else {
  check(packet.0==50,"command RPC")
  let count=Int(try reader.integer(4))
  check(NativeSAMPProtocol.Reader.text(try reader.bytes(count*8))==text,"channel CP1251 wire round trip")
 }
 check(reader.remaining==0,"exact payload")
 check(try BarvikhaChatRouting.wireText("/car",channel:channel)=="/car","explicit command bypasses channel")
}
rejected("");rejected("   ");rejected("🙂");rejected("abc\\u{0000}def");rejected("abc\\ndef")
rejected(String(repeating:"я",count:101));rejected("/"+String(repeating:"я",count:1024))
check(try BarvikhaChatRouting.wireText(String(repeating:"я",count:100),channel:.family).hasPrefix("/fam "),"100 CP1251 bytes accepted")
check(try BarvikhaChatRouting.wireText("/"+String(repeating:"я",count:1023),channel:.vip).count==1024,"1024-byte command accepted")
let before=sender.sent.count;sender.joined=false;sender.sendChat("offline")
check(sender.sent.count==before,"no send while disconnected")
let russian=Data([0xd0,0x90]) // valid UTF-8 too: must remain CP1251 Рђ, not А.
check(NativeSAMPTextCodec.decode(russian)=="Рђ","do not reinterpret valid CP1251 as UTF-8")
check(try NativeSAMPTextCodec.encode("Привет")==Data([0xcf,0xf0,0xe8,0xe2,0xe5,0xf2]),"server UI codec matches chat")
let report:[String:Any]=["checks":checks,"failures":0,"channels":BarvikhaChatChannel.allCases.map{$0.rawValue},"scope":"Actual Swift routing, NativeSAMPClient.sendChat and wire/text codecs; no UIKit or live server"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
print("Chat wire checks passed:",checks)
'''
    (output/'main.swift').write_text(main,encoding='utf-8')
    exe=output/'check-chat'
    subprocess.run(['xcrun','swiftc','-swift-version','5',*sources,str(output/'main.swift'),'-o',str(exe)],check=True)
    subprocess.run([str(exe),str(output/'chat-wire-validation.json')],check=True)
    scrollback=output/'check-chat-scrollback'
    local_main=output/'scrollback'
    local_main.mkdir(exist_ok=True)
    local_source=local_main/'main.swift'
    local_source.write_text((here/'check_chat_scrollback.swift').read_text(encoding='utf-8'),encoding='utf-8')
    subprocess.run(['xcrun','swiftc','-swift-version','5',str(here/'NativeBarvikhaChatRouting.swift'),
                    str(local_source),'-o',str(scrollback)],check=True)
    subprocess.run([str(scrollback)],check=True)
    font_test=output/'check-chat-font-size'
    subprocess.run(['xcrun','swiftc','-swift-version','5',str(here/'NativeBarvikhaChatFontSize.swift'),
                    str(here/'check_chat_font_size.swift'),'-o',str(font_test)],check=True)
    suite='org.barvikha.relivenative.chat-font-test.'+uuid.uuid4().hex
    for phase in ('write','read'):
        subprocess.run([str(font_test),phase,suite],check=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();run(a.engine,a.output)
