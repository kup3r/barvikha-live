// SPDX-License-Identifier: AGPL-3.0-only
// Real owner-server wire check. No rendering or gameplay acceptance is claimed.
import Foundation

guard let target=ProcessInfo.processInfo.environment["SAMP_TARGET"], !target.isEmpty else { exit(64) }
let nickname="BarvikhaQA_"+String(UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(6))
let identity=try NativeSAMPProtocol.installationID(source:Data(UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(20).utf8))
let client=NativeSAMPClient(address:target,nickname:nickname,version:.v037,installationID:identity)
var accepted=false,dialogSeen=false,dialogAnswered=false,spawned=false,unexpectedDialog=false
var spawnSkin:Int?,position:[Float]?
client.onState={state in if state == .accepted {accepted=true}}
client.onClass={_ in if dialogAnswered {_ = client.requestSpawn()}}
client.onRawRPC={rpc in
    guard rpc.id==61 else{return}
    do {
        var r=try NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits)
        let id=try r.integer(2),style=try r.integer(1)
        // Only our documented non-account foundation test entrance may be answered.
        guard id==1300,style==0 else{unexpectedDialog=true;return}
        dialogSeen=true
        guard !dialogAnswered else{return}
        var answer=NativeSAMPProtocol.Writer()
        answer.integer(1300,size:2);answer.integer(1,size:1)
        answer.integer(65535,size:2);answer.text8(Data())
        dialogAnswered=client.sendRPC(62,answer)
    }catch{unexpectedDialog=true}
}
client.onSpawn={info in
    spawnSkin=Int(info.skin)
    position=[info.position.x,info.position.y,info.position.z]
    spawned=true
}
client.connect(automaticPolling:false)
let deadline=ProcessInfo.processInfo.systemUptime+28
while ProcessInfo.processInfo.systemUptime<deadline && !spawned && !unexpectedDialog {
    client.poll()
    if client.state == .failed{break}
    Thread.sleep(forTimeInterval:0.01)
}
let initialized=client.receivedRPCs.contains(139)
let pass=accepted && initialized && dialogSeen && dialogAnswered && spawned && spawnSkin==8
let report:[String:Any]=[
    "status":pass ? "PASS":"FAIL",
    "scope":"One headless macOS instance of the native Swift/Go SA-MP client on the owner's Foundation server",
    "transportAccepted":accepted,"InitGameRPC139":initialized,
    "expectedEntranceDialog1300":dialogSeen,"dialogResponseSent":dialogAnswered,
    "serverSpawnObserved":spawned,"unexpectedDialog":unexpectedDialog,
    "spawnSkin":spawnSkin.map{$0 as Any} ?? NSNull(),"position":position.map{$0 as Any} ?? NSNull(),
    "receivedRPCs":client.receivedRPCs.sorted().map(Int.init),
    "renderedGameTested":false,"iPhoneTested":false,"barvikhaResourcesTested":false
]
client.disconnect()
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys])
    .write(to:URL(fileURLWithPath:"foundation-wire-result.json"),options:.atomic)
print(String(data:try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys]),encoding:.utf8)!)
exit(pass ? 0:1)
