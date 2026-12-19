"""Local source changes after the 0.17 names patch; never builds or publishes."""
from pathlib import Path
import shutil

def patch(app:Path):
    here=Path(__file__).resolve().parent
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:100]);p.write_text(s.replace(before,after),encoding='utf-8')
    for name in ['NativeBarvikhaClientState.swift','NativeBarvikhaDialogs.swift','NativeBarvikhaInventory.swift']:
        shutil.copy2(here/name,app/'BarvikhaLauncher'/name)
    shutil.copy2(here/'NativeBarvikhaChatPanel.swift',app/'NativeChatPanel.swift')
    shutil.copy2(here/'NativeBarvikhaChatRouting.swift',app/'BarvikhaLauncher/NativeBarvikhaChatRouting.swift')
    shutil.copy2(here/'NativeBarvikhaCityMap.swift',app/'NativeCityMapViewController.swift')
    edit('NativeGameHUD.swift',r'cashChange.text = "\(change < 0 ? "-" : "+")$\(abs(change))"',r'cashChange.text = "\(change < 0 ? "-" : "+") \(Self.barvikhaMoney(abs(change))) ₽"')
    # Keep the original independently tested dialog wire encoder, replace UIKit.
    ui=app/'NativeSAMPServerUI.swift';s=ui.read_text(encoding='utf-8');ui.write_text(s[:s.index('#if canImport(UIKit)')],encoding='utf-8')
    f='NativeSAMPClient.swift'
    edit(f,'    var onChat:((String)->Void)?','''    var onCash:((Int)->Void)?
    private(set) var serverCash=0
    var onBarvikhaUI:((String)->Void)?
    private var barvikhaUIAnnounced=false
    var onChat:((String)->Void)?''')
    edit(f,'        health=100;armour=0;preciseHealth=100;', '        serverCash=0;onCash?(0);barvikhaUIAnnounced=false\n        health=100;armour=0;preciseHealth=100;')
    edit(f,'        for (weapon,amount)in info.weapons{','''        if gameplayGeneration==epoch,!barvikhaUIAnnounced {barvikhaUIAnnounced=true;sendChat("/bvui2")}
        for (weapon,amount)in info.weapons{''')
    edit(f,'        case 14:\n','''        case 18,20:
            if let amount=try BarvikhaMoneyRPC.amount(id:rpc.id,data:rpc.data,bits:rpc.bits,current:serverCash){serverCash=amount;onCash?(amount)}
        case 14:
''')
    edit(f,'            if !consumeBarvikhaName(line) {onChat?(line)}','''            if line.hasPrefix(BarvikhaClientState.prefix){onBarvikhaUI?(line)}
            else if !consumeBarvikhaName(line) {onChat?(line)}''')
    f='NativeSAMPWorldConnection.swift'
    edit(f,'        client.onChat = {','''        client.onCash = {[weak self] in self?.onEvent?(["t":"cash","amount":$0])}
        client.onBarvikhaUI = {[weak self] line in
            guard let self else{return}
            self.onEvent?(["t":"barvikhaUI","line":line,"source":self.client,"generation":self.client.gameplayGeneration])
        }
        client.onChat = {''')
    f='NativeMultiplayerClient.swift'
    edit(f,'            case "chat":if let line=message["text"]', '''            case "cash":if let amount=message["amount"]as?Int{self.cash=amount}
            case "chat":if let line=message["text"]''')
    f='NativeGameViewController.swift'
    edit(f,'    private let barvikhaNameTags=BarvikhaNameTagsView(frame:.zero)', '''    private let barvikhaNameTags=BarvikhaNameTagsView(frame:.zero)
    private let barvikhaClientState=BarvikhaClientState()
    private weak var barvikhaInventoryPanel:NativeBarvikhaInventoryController?
    private var barvikhaGeneration:UInt64?
    private weak var barvikhaObservedClient:NativeSAMPClient?
    private var barvikhaInventoryRequested=false
    private var barvikhaPendingInventory:BarvikhaInventory?
    private var barvikhaWantsMap=false''')
    edit(f,'        menu.setImage(BarvikhaArt.image(', '''        let inventory=button("",action:#selector(openBarvikhaInventory))
        inventory.setImage(BarvikhaTheme.symbol("backpack.fill"),for:.normal);inventory.tintColor = .white
        inventory.backgroundColor=BarvikhaArt.panel;inventory.layer.cornerRadius=9
        inventory.accessibilityLabel="Инвентарь";inventory.accessibilityIdentifier="barvikha.hud.inventory"
        gameplayTouchControls.addSubview(inventory)
        NSLayoutConstraint.activate([inventory.leadingAnchor.constraint(equalTo:mapButton.leadingAnchor,constant:90),inventory.topAnchor.constraint(equalTo:mapButton.bottomAnchor,constant:10),inventory.widthAnchor.constraint(equalToConstant:35),inventory.heightAnchor.constraint(equalToConstant:35)])
        menu.setImage(BarvikhaArt.image(''')
    edit(f,'    @objc private func openBarvikhaStats()', '''    @objc private func openBarvikhaInventory() {
        guard sessionPlayable,presentedViewController==nil,!barvikhaInventoryRequested else{return}
        resetControls();barvikhaInventoryRequested=true;network.sendChat("/inv")
        DispatchQueue.main.asyncAfter(deadline:.now()+6){[weak self] in self?.barvikhaInventoryRequested=false}
    }
    private func flushBarvikhaMenus() {
        guard presentedViewController==nil,sessionPlayable else{return}
        if let value=barvikhaPendingInventory {
            barvikhaPendingInventory=nil;resetControls()
            let client=(network.legacy as? NativeSAMPWorldConnection)?.client
            let name=client.flatMap{c in c.localID.map{c.displayName(for:$0)}} ?? "Игрок"
            let panel=NativeBarvikhaInventoryController(snapshot:value,name:name)
            panel.onUse={[weak self] token,item in self?.network.sendChat("/useitem \\(token) \\(item)")}
            panel.onRefresh={[weak self] in self?.network.sendChat("/inv")}
            barvikhaInventoryPanel=panel;present(panel,animated:true)
        }else if barvikhaWantsMap{barvikhaWantsMap=false;openMap()}
    }
    private func receiveBarvikhaUI(_ line:String) {
        guard let event=barvikhaClientState.consume(line)else{return}
        switch event {
        case .inventory(let value,let open):
            barvikhaInventoryRequested=false
            if let panel=barvikhaInventoryPanel,panel.presentingViewController != nil,!panel.isBeingDismissed {panel.update(value)}
            else if open{barvikhaPendingInventory=value}
        case .places(let values,let open):
            if barvikhaClientState.routeDistance.confirmed==nil {gameHUD.setBarvikhaRouteRange(nil)}
            if let map=presentedViewController as? NativeCityMapViewController{map.updatePlaces(values,favorites:barvikhaClientState.favorites,quickGPS:barvikhaClientState.quickGPS)}
            else if open{barvikhaWantsMap=true}
        case .waypoint(let place):
            let point=place.map{SIMD2($0.x,$0.y)};gameHUD.radar.waypoint=point
            (presentedViewController as? NativeCityMapViewController)?.serverWaypoint(place)
            refreshBarvikhaRouteRange()
        case .closed:break
        }
    }
    @objc private func openBarvikhaStats()''')
    edit(f,'        gameHUD.updateBarvikhaNorth()','''        if let client=(network.legacy as? NativeSAMPWorldConnection)?.client,barvikhaGeneration != client.gameplayGeneration {
            barvikhaGeneration=client.gameplayGeneration;barvikhaClientState.reset();barvikhaInventoryRequested=false
            barvikhaInventoryPanel?.invalidate();barvikhaInventoryPanel=nil
        }
        gameHUD.updateBarvikhaNorth()''')
    edit(f,'    @objc private func openMap() {','''    @objc private func openMap() {openBarvikhaMap()}
    private func openBarvikhaMap(focus:BarvikhaPlace?=nil) {''')
    edit(f,'        map.modalPresentationStyle = .overFullScreen','''        map.updatePlaces(barvikhaClientState.places,favorites:barvikhaClientState.favorites,quickGPS:barvikhaClientState.quickGPS)
        let mapClient=barvikhaObservedClient,mapGeneration=barvikhaGeneration
        if let focus,isCurrentBarvikhaMapSession(mapClient,mapGeneration),barvikhaClientState.activeWaypoint==focus {
            map.focusActiveRoute(focus)
        }
        if mapClient != nil {
            map.onPersonalPin={[weak self,weak mapClient] in
                guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration) else{return}
                self.barvikhaClientState.suppressLocalPinRange();self.gameHUD.setBarvikhaRouteRange(nil)
            }
            map.onGPS={[weak self,weak mapClient] id in
                guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration),
                      id==0 || self.barvikhaClientState.places.contains(where:{$0.id==id}) else{return false}
                self.network.sendChat("/gps \\(id)")
                return true
            }
            map.onConfirmedGPS={[weak self,weak mapClient] place in
                guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration)else{return nil}
                self.barvikhaClientState.recordConfirmedGPSChoice(place)
                return self.barvikhaClientState.quickGPS
            }
            map.onToggleFavorite={[weak self,weak mapClient] id in
                guard let self,self.isCurrentBarvikhaMapSession(mapClient,mapGeneration)else{return nil}
                let change=self.barvikhaClientState.toggleFavorite(id)
                return (self.barvikhaClientState.favorites,change)
            }
        }
        map.modalPresentationStyle = .overFullScreen''')
    edit(f,'        heldKeys.removeAll();firePressed=false\n        let map = NativeCityMapViewController','        resetControls();synchronizeBarvikhaGeneration()\n        let map = NativeCityMapViewController')
    edit(f,'        case "rpc":\n','''        case "cash":gameHUD.updateCash(network.cash)
        case "barvikhaUI":
            if let line=event["line"]as?String,let source=event["source"]as?NativeSAMPClient,
               let generation=event["generation"]as?UInt64,source.gameplayGeneration==generation,
               source===(network.legacy as? NativeSAMPWorldConnection)?.client {receiveBarvikhaUI(line)}
        case "rpc":
''')
    patch_pickups(app)

def patch_pickups(app:Path):
    here=Path(__file__).resolve().parent
    shutil.copy2(here/'NativeBarvikhaPickups.swift',app/'BarvikhaLauncher/NativeBarvikhaPickups.swift')
    def edit(name,before,after):
        p=app/name;s=p.read_text(encoding='utf-8');assert s.count(before)==1,(name,before[:70]);p.write_text(s.replace(before,after),encoding='utf-8')
    f='NativeWorldRenderer.swift'
    edit(f,'    private(set) var barvikhaDrawCount=0','''    private let barvikhaProjectionLock=NSLock()
    private var storedBarvikhaProjection:simd_float4x4?
    var barvikhaProjection:simd_float4x4?{barvikhaProjectionLock.lock();defer{barvikhaProjectionLock.unlock()};return storedBarvikhaProjection}
    private(set) var barvikhaDrawCount=0''')
    edit(f,'        let matrix=projection*viewMatrix','''        let matrix=projection*viewMatrix
        barvikhaProjectionLock.lock();storedBarvikhaProjection=matrix;barvikhaProjectionLock.unlock()''')
    f='NativeGameViewController.swift'
    edit(f,'    private var barvikhaInventoryRequested=false','''    private var barvikhaInventoryRequested=false
    private let barvikhaPickups=BarvikhaPickupOverlay(frame:.zero)
    private let barvikhaEnter=UIButton(type:.system)''')
    edit(f,'        let inventory=button("",action:', '''        barvikhaPickups.frame=view.bounds;barvikhaPickups.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        view.insertSubview(barvikhaPickups,belowSubview:gameplayTouchControls)
        barvikhaEnter.setTitle("Войти / выйти",for:.normal);barvikhaEnter.setTitleColor(.white,for:.normal);barvikhaEnter.backgroundColor=BarvikhaTheme.red;barvikhaEnter.layer.cornerRadius=10;barvikhaEnter.translatesAutoresizingMaskIntoConstraints=false;barvikhaEnter.isHidden=true
        gameplayTouchControls.addSubview(barvikhaEnter);barvikhaEnter.addTarget(self,action:#selector(useBarvikhaEntrance),for:.touchUpInside)
        NSLayoutConstraint.activate([barvikhaEnter.centerXAnchor.constraint(equalTo:view.safeAreaLayoutGuide.centerXAnchor),barvikhaEnter.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-12),barvikhaEnter.widthAnchor.constraint(equalToConstant:170),barvikhaEnter.heightAnchor.constraint(equalToConstant:40)])
        let inventory=button("",action:''')
    edit(f,'    @objc private func openBarvikhaInventory()', '''    @objc private func useBarvikhaEntrance(){guard sessionPlayable,presentedViewController==nil,let id=barvikhaPickups.nearest else{return};resetControls();_=network.legacy?.send(["t":"rpc","data":BarvikhaEntrancePickup.collect(id)])}
    @objc private func openBarvikhaInventory()''')
    edit(f,'    private func receiveBarvikhaUI(_ line:String) {','''    private func isCurrentBarvikhaMapSession(_ client:NativeSAMPClient?,_ generation:UInt64?)->Bool{
        guard !gameStopped,sessionPlayable,let client,let generation,
              client===(network.legacy as? NativeSAMPWorldConnection)?.client else{return false}
        return client.gameplayGeneration==generation
    }
    private func synchronizeBarvikhaGeneration(){
        let client=(network.legacy as? NativeSAMPWorldConnection)?.client,generation=client?.gameplayGeneration
        if barvikhaObservedClient !== client || barvikhaGeneration != generation {
            barvikhaObservedClient=client;barvikhaGeneration=generation;barvikhaClientState.reset()
            barvikhaInventoryRequested=false;barvikhaPendingInventory=nil;barvikhaWantsMap=false;barvikhaPickups.reset();barvikhaEnter.isHidden=true
            gameHUD.radar.waypoint=nil;gameHUD.setBarvikhaRouteRange(nil)
            (presentedViewController as? NativeCityMapViewController)?.invalidateServerSession()
            barvikhaInventoryPanel?.invalidate();barvikhaInventoryPanel=nil
        }
    }
    private func receiveBarvikhaUI(_ line:String) {
        synchronizeBarvikhaGeneration()''')
    before='''        if let client=(network.legacy as? NativeSAMPWorldConnection)?.client,barvikhaGeneration != client.gameplayGeneration {
            barvikhaGeneration=client.gameplayGeneration;barvikhaClientState.reset();barvikhaInventoryRequested=false
            barvikhaInventoryPanel?.invalidate();barvikhaInventoryPanel=nil
        }
        gameHUD.updateBarvikhaNorth()'''
    edit(f,before,'''        synchronizeBarvikhaGeneration();flushBarvikhaMenus()
        barvikhaPickups.update(player:renderer.position,matrix:renderer.barvikhaProjection,enabled:sessionPlayable && currentVehicle==nil)
        barvikhaEnter.isHidden=barvikhaPickups.nearest==nil || presentedViewController != nil
        gameHUD.updateBarvikhaNorth()''')
    edit(f,'                if let object=try NativeSAMPObjects.decode(rpc)', '''                if let pickup=try BarvikhaEntrancePickup.decode(rpc){barvikhaPickups.receive(pickup)}
                else if let object=try NativeSAMPObjects.decode(rpc)''')

if __name__=='__main__':
    import argparse
    p=argparse.ArgumentParser();p.add_argument('app',type=Path);patch(p.parse_args().app)
