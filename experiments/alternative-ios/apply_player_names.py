from pathlib import Path
import shutil

def patch(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaPlayerNames.swift',app/'BarvikhaLauncher/NativeBarvikhaPlayerNames.swift')
    shutil.copy2(here/'NativeBarvikhaNameTags.swift',app/'BarvikhaLauncher/NativeBarvikhaNameTags.swift')
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:80]);p.write_text(s.replace(before,after),encoding='utf-8')
    file='NativeSAMPClient.swift'
    edit(file,'    private(set) var roster:[UInt16:String]=[:]', '''    private(set) var roster:[UInt16:String]=[:]
    private var barvikhaNames=BarvikhaPlayerNames()
    func displayName(for id:UInt16)->String {
        barvikhaNames.display(id,roster:roster,localID:localID,nickname:nickname,streamName:players[id]?.name)
    }
    private func consumeBarvikhaName(_ line:String)->Bool {
        guard line.hasPrefix(BarvikhaPlayerNames.prefix) else{return false}
        if let id=barvikhaNames.consume(line) {
            if let record=barvikhaNames.records[id] {roster[id]=record.display}
            else {roster.removeValue(forKey:id)}
            if var player=players[id] {player.name=displayName(for:id);players[id]=player;publishedPlayers()}
            onRoster?(roster)
        }
        return true
    }''')
    edit(file,'players.removeAll();roster.removeAll();vehicles.removeAll();receivedRPCs.removeAll()',
         'players.removeAll();roster.removeAll();barvikhaNames=BarvikhaPlayerNames();vehicles.removeAll();receivedRPCs.removeAll()')
    edit(file,'roster[intro.id]=nickname;onRoster?(roster)','roster[intro.id]=displayName(for:intro.id);onRoster?(roster)')
    edit(file,'            roster[id]=name;onRoster?(roster)','''            barvikhaNames.joined(id,latin:name)
            roster[id]=barvikhaNames.records[id]?.display ?? name;onRoster?(roster)''')
    edit(file,'if var player=players[id]{player.name=name;players[id]=player;publishedPlayers()}',
         'if var player=players[id]{player.name=displayName(for:id);players[id]=player;publishedPlayers()}')
    edit(file,'            roster.removeValue(forKey: id)','            barvikhaNames.forget(id);roster.removeValue(forKey: id)')
    edit(file,'name: roster[id] ?? "Player \\(id)"','name: displayName(for:id)')
    edit(file,'onChat?(NativeSAMPProtocol.Reader.text(try r.bytes(count*8)))', '''let line=NativeSAMPProtocol.Reader.text(try r.bytes(count*8))
            if !consumeBarvikhaName(line) {onChat?(line)}''')
    edit(file,'onChat?("\\(players[id]?.name ?? "Player \\(id)"): \\(line)")','onChat?("\\(displayName(for:id)): \\(line)")')
    file='NativeGameViewController.swift'
    edit(file,'let nick=samp?.nickname ?? UserDefaults.standard.string(forKey:"nickname") ?? "Игрок"',
         'let nick=samp.flatMap{client in client.localID.map{client.displayName(for:$0)}} ?? UserDefaults.standard.string(forKey:"nickname") ?? "Игрок"')
    edit(file,'        let unhandled=Set(presses.filter{$0.key == nil})','''        if presses.contains(where:{$0.key?.keyCode == .keyboardTab}),sessionPlayable,presentedViewController==nil {
            resetControls();network.sendChat("/tab");return
        }
        let unhandled=Set(presses.filter{$0.key == nil})''')
    edit(file,'legacyInput.action=currentVehicle != nil ? hopInput:heldKeys.contains(.keyboardTab)',
         'legacyInput.action=currentVehicle != nil ? hopInput:false')
    edit(file,'    private let chatFeed = NativeHUDTextLabel()',
         '    private let chatFeed = NativeHUDTextLabel()\n    private let barvikhaNameTags=BarvikhaNameTagsView(frame:.zero)')
    edit(file,'        view.bringSubviewToFront(chatFeed)', '''        barvikhaNameTags.frame=view.bounds;barvikhaNameTags.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        view.insertSubview(barvikhaNameTags,belowSubview:chatFeed)
        view.bringSubviewToFront(chatFeed)''')
    edit(file,'            self.renderer?.remotePlayers=players','''            self.renderer?.remotePlayers=players
            self.renderer?.onBarvikhaNameTags = {[weak self] tags in
                DispatchQueue.main.async {self?.barvikhaNameTags.update(tags)}
            }''')
    file='NativeWorldRenderer.swift'
    edit(file,'    var remotePlayers: [RemotePlayer] = []','''    var onBarvikhaNameTags:(([BarvikhaNameTag])->Void)?
    private var barvikhaNameTagTime:Double=0
    var remotePlayers: [RemotePlayer] = []''')
    edit(file,'        let matrix=projection*viewMatrix','''        let matrix=projection*viewMatrix
        if now-barvikhaNameTagTime>=0.1 {
            barvikhaNameTagTime=now
            var tags=[BarvikhaNameTag]()
            let currentNames=Dictionary(uniqueKeysWithValues:remotePlayers.map{($0.id,$0.name)})
            let nearby=presentedRemotePlayers.filter{!$0.passive && simd_distance($0.position,eye)<60}
                .sorted{simd_distance_squared($0.position,eye)<simd_distance_squared($1.position,eye)}.prefix(32)
            for player in nearby {
                let head=player.position+SIMD3<Float>(0,0,player.crouching ? 1.45:2.1)
                guard let point=BarvikhaNameTag.project(head,matrix:matrix),hasClearShot(from:eye,to:head,excluding:[]) else{continue}
                // Names are current server metadata, independent of buffered poses.
                tags.append(.init(id:player.id,name:currentNames[player.id] ?? player.name,point:point,health:player.life))
            }
            onBarvikhaNameTags?(tags)
        }''')
