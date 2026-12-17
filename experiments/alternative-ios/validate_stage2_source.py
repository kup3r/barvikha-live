"""Check local composition and new Swift syntax. Does not run Apple Swift/UIKit."""
from pathlib import Path
import argparse,hashlib,json,plistlib,sys

def run(engine:Path,report:Path,modules:Path|None=None):
    if modules:sys.path.insert(0,str(modules.resolve()))
    import tree_sitter,tree_sitter_swift
    parser=tree_sitter.Parser(tree_sitter.Language(tree_sitter_swift.language()))
    here=Path(__file__).resolve().parent;app=engine/'ios/App'
    mapping={name:'BarvikhaLauncher/'+name for name in ['NativeBarvikhaClientState.swift','NativeBarvikhaDialogs.swift','NativeBarvikhaInventory.swift','NativeBarvikhaPickups.swift','NativeBarvikhaChatRouting.swift','NativeBarvikhaChatStyle.swift']}
    mapping.update({'NativeBarvikhaChatPanel.swift':'NativeChatPanel.swift','NativeBarvikhaCityMap.swift':'NativeCityMapViewController.swift'})
    checked=[]
    for name,destination in mapping.items():
        data=(here/name).read_bytes();assert data==(app/destination).read_bytes(),name
        tree=parser.parse(data);todo=[tree.root_node];errors=[]
        while todo:
            node=todo.pop()
            if node.type=='ERROR' or node.is_missing:errors.append((node.type,list(node.start_point)))
            todo.extend(node.children)
        assert not errors,(name,errors)
        checked.append(dict(file=name,sha256=hashlib.sha256(data).hexdigest(),syntaxErrors=0))
    controller=(app/'NativeGameViewController.swift').read_text(encoding='utf-8')
    client=(app/'NativeSAMPClient.swift').read_text(encoding='utf-8')
    adapter=(app/'NativeSAMPWorldConnection.swift').read_text(encoding='utf-8')
    network=(app/'NativeMultiplayerClient.swift').read_text(encoding='utf-8')
    for value in ['barvikha.hud.inventory','#selector(openBarvikhaInventory)','network.sendChat("/inv")','flushBarvikhaMenus','barvikhaPendingInventory','case .inventory(let value,let open)','case "cash":gameHUD.updateCash(network.cash)']:
        assert value in controller,value
    assert 'case 18,20:' in client and 'onCash?(amount)' in client
    assert 'client.onCash =' in adapter and '"t":"cash","amount":$0' in adapter
    assert 'case "cash":if let amount=message["amount"]as?Int{self.cash=amount}' in network
    assert 'hasPrefix(BarvikhaClientState.prefix)' in client
    assert '/bvui2' in client and 'barvikhaUIAnnounced' in client
    plist=plistlib.loads((app/'Info.plist').read_bytes());assert plist['CFBundleShortVersionString']=='0.20.0' and plist['CFBundleVersion']=='28'
    assert 'NativeSAMPDialogController' not in (app/'NativeSAMPServerUI.swift').read_text(encoding='utf-8')
    result=dict(status='PASS',scope='Source composition on pinned engine and tree-sitter syntax for eight authored Swift files. Static cash/UI wiring checks only; not Apple type checking, UIKit rendering, Metal, IPA or iPhone testing.',swiftFiles=checked,sourceWiringChecked=True,appleSwiftTestsExecuted=False,UIKitPreviewExecuted=False,IPACompiled=False,deviceGameplayTested=False,version='0.20.0',build=28)
    report.parent.mkdir(parents=True,exist_ok=True);report.write_text(json.dumps(result,indent=2),encoding='utf-8');print('PASS: eight Swift source files and static wiring; Xcode build pending')

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('report',type=Path);p.add_argument('--modules',type=Path);a=p.parse_args();run(a.engine,a.report,a.modules)
