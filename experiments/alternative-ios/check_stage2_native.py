"""Run the actual Swift money decoder, inventory/GPS store and pickup codec.

Requires Apple's Swift compiler. A source/syntax check is not this runtime test.
"""
from pathlib import Path
import argparse,subprocess,json

def run(engine:Path,output:Path):
    here=Path(__file__).resolve().parent;output.mkdir(parents=True,exist_ok=True);app=engine/'ios/App'
    sources=[]
    for name,path in [('Protocol',app/'NativeSAMPProtocol.swift'),('ClientState',here/'NativeBarvikhaClientState.swift'),('MapIntent',here/'NativeBarvikhaMapIntent.swift'),('PauseActions',here/'NativeBarvikhaPauseActions.swift'),('ServerUI',app/'NativeSAMPServerUI.swift'),('TextCodec',app/'NativeSAMPTextCodec.swift'),('PhoneActions',here/'NativeBarvikhaPhoneActions.swift'),('WorldCollision',app/'WorldCollision.swift')]:
        dest=output/(name+'.swift');dest.write_bytes(path.read_bytes());sources.append(str(dest.resolve()))
    pickup=(here/'NativeBarvikhaPickups.swift').read_text(encoding='utf-8').split('final class BarvikhaPickupOverlay',1)[0].replace('import UIKit','import Foundation')
    dest=output/'Pickup.swift';dest.write_text(pickup,encoding='utf-8');sources.append(str(dest.resolve()))
    frames=json.loads((here.parents[1]/'research/stage3-server-validation.json').read_text())['nativeUIFrames']
    marker_snapshots=json.loads((here/'gps-marker-filter-fixture.json').read_text())['snapshots']
    main='''import Foundation
import simd
var checks=0
func check(_ value:Bool,_ label:String){precondition(value,label);checks+=1}
func signed(_ amount:Int32)->Data{var w=NativeSAMPProtocol.Writer();w.integer(UInt32(bitPattern:amount),size:4);return w.data}
func badMoney(_ data:Data,bits:Int,current:Int=0){do{_ = try BarvikhaMoneyRPC.amount(id:18,data:data,bits:bits,current:current);preconditionFailure("Invalid cash accepted")}catch{checks+=1}}
check(try BarvikhaMoneyRPC.amount(id:18,data:signed(1000),bits:32,current:0)==1000,"starter balance reaches actual money reducer")
check(try BarvikhaMoneyRPC.amount(id:18,data:signed(-150),bits:32,current:1000)==850,"signed delta")
check(try BarvikhaMoneyRPC.amount(id:20,data:Data(),bits:0,current:999)==0,"real reset RPC20")
check(try BarvikhaMoneyRPC.amount(id:77,data:Data(),bits:0,current:10)==nil,"unrelated RPC ignored")
badMoney(Data([1,2]),bits:32);badMoney(signed(1),bits:8);badMoney(signed(1),bits:32,current:Int(Int32.max))
let model=BarvikhaClientState()
let frames:[String]=FRAMES
var snapshots=0,catalogues=0,opens=[Bool]()
for frame in frames{if let event=model.consume(frame){switch event{case .inventory(_,let open):snapshots+=1;opens.append(open);case .places:catalogues+=1;default:break}}}
check(snapshots==2 && catalogues==1,"actual Pawn VM snapshots commit at their end frames")
check(opens==[true,false],"operation ACK refresh does not request reopening a closed inventory")
check(model.inventory?.capacity==48 && model.inventory?.items.first?.name=="Хлеб","real CP1251 item title decoded losslessly")
check(model.places.count==8 && Set(model.places.map(\\.category)).count==5,"all configured GPS groups admitted")
check(model.places.first?.name=="Правительство","real Cyrillic GPS label")
let government=model.places.first!
check(BarvikhaPlace.catalogue(model.places,query:"  ПРАВИТЕЛЬ ").first?.places==[government],"GPS search matches actual Cyrillic snapshot without changing ID or coordinates")
let searchPlaces:[BarvikhaPlace]=[
    .init(id:3,category:1,name:"Приёмная",x:1,y:2,z:3),
    .init(id:8,category:4,name:"Автосалон",x:-32,y:2717,z:4.05),
    .init(id:18,category:4,name:"Магазин",x:4,y:5,z:6)
]
check(BarvikhaPlace.catalogue(searchPlaces,query:"  ")[1].places==[searchPlaces[0]],"clearing the query restores grouped server snapshot")
check(BarvikhaPlace.catalogue(searchPlaces,query:"услуги  салон").first?.places==[searchPlaces[1]],"multi-word search combines category and place")
check(["  GPS  №8 ","№ 8","GPS8"].allSatisfy{BarvikhaPlace.catalogue(searchPlaces,query:$0).first?.places==[searchPlaces[1]]},"GPS number selects exact server ID, not a substring")
check(BarvikhaPlace.catalogue(searchPlaces,query:"приемная").first?.places==[searchPlaces[0]],"Cyrillic search matches е and ё equally")
check(BarvikhaPlace.catalogue(searchPlaces,query:"дом 33").isEmpty,"search creates neither missing categories nor guessed coordinates")
if case .waypoint(let value)?=model.consume("~BVU2~W|1"){check(value?.id==1,"server-confirmed GPS target")}else{preconditionFailure("missing waypoint")}
check(model.activeWaypoint?.id==1 && model.consume("~BVU2~W|900")==nil,"pause only sees an actual acknowledged catalogue target")
_ = model.consume("~BVU2~W|0");check(model.activeWaypoint==nil,"server clearing GPS hides pause preview")
_ = model.consume("~BVU2~W|1")
let original=model.inventory
check(model.consume("~BVU2~E|1")==nil && model.inventory==original,"stale end cannot reapply a snapshot")
_ = model.consume("~BVU2~B|99|8|1|1");check(model.inventory==original,"begin does not erase current items")
_ = model.consume("~BVU2~I|99|0|1|1|zz");check(model.consume("~BVU2~E|99")==nil,"malformed hex cannot complete inventory")
_ = model.consume("~BVU2~B|100|8|1|1");_ = model.consume("~BVU2~I|100|0|1|2|d5ebe5e1")
if case .inventory(let value,_)?=model.consume("~BVU2~E|100"){check(value.items.first?.quantity==2,"valid refreshed inventory")}else{preconditionFailure("no refreshed snapshot")}
check(model.consume("~BVU2~B|99|8|1|1")==nil,"old revision denied")
check(model.consume("~BVU2~B|101|999|1|1")==nil,"unbounded slots denied")
_ = model.consume("~BVU2~B|101|8|2|1");_ = model.consume("~BVU2~I|101|0|1|1|d5ebe5e1");_ = model.consume("~BVU2~I|101|1|1|1|d5ebe5e1");check(model.consume("~BVU2~E|101")==nil,"duplicate item IDs cannot become actionable slots")
model.reset();check(model.inventory==nil && model.places.isEmpty && model.activeWaypoint==nil && model.latestInventoryToken==0,"disconnect clears account-specific UI state including pause preview")
var w=NativeSAMPProtocol.Writer();w.integer(3,size:4);w.integer(1318,size:4);w.integer(1,size:4);w.vector(SIMD3(1,2,3))
if case .create(let value)?=try BarvikhaEntrancePickup.decode(.init(id:95,data:w.data,bits:w.bits)){check(value.id==3 && value.position==SIMD3(1,2,3),"actual standard CreatePickup payload")}else{preconditionFailure("no entrance")}
let collected=try NativeSAMPProtocol.rpc(BarvikhaEntrancePickup.collect(3));check(collected.id==131 && collected.bits==32,"pickup collect is standard RPC131")
// BEGIN GPS PREVIEW CHECKS
var intent=BarvikhaMapIntent()
let marketPoint=BarvikhaPlace(id:8,category:4,name:"Автосалон",x:-32,y:2717,z:4.05)
let otherPoint=BarvikhaPlace(id:4,category:2,name:"Автовокзал",x:1,y:2,z:3)
let updatedMarket=BarvikhaPlace(id:8,category:4,name:"Автосалон",x:-31,y:2718,z:4.05)
let previewPlaces=[marketPoint,otherPoint]
check(intent.take()==nil,"unchanged map close has no travel intent")
intent.preview(marketPoint)
check(intent.previewedPlace==marketPoint && intent.awaitingGPS==nil && intent.take()==nil,"row selection only previews and close does not dispatch")
intent.preview(marketPoint);intent.cancelPreview()
check(intent.requestPreview(in:previewPlaces)==nil && intent.take()==nil,"cancelled preview never sends GPS or travel")
intent.preview(marketPoint)
check(intent.requestPreview(in:previewPlaces)==8 && intent.requestPreview(in:previewPlaces)==nil,"explicit confirmation yields the real ID exactly once")
check(intent.awaitingGPS==marketPoint && intent.take()==nil,"closing before ACK never requests travel")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces)
intent.acknowledgeGPS(otherPoint);intent.acknowledgeGPS(nil)
check(intent.selection==nil && intent.awaitingGPS==marketPoint,"mismatched and GPS-off ACKs do not authorize the pending selection")
intent.acknowledgeGPS(marketPoint)
check(intent.take() == .gps(8) && intent.take()==nil,"matching GPS ACK creates a single map-close intent")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces);intent.acknowledgeGPS(marketPoint);intent.acknowledgeGPS(nil)
check(intent.take()==nil,"server clearing an acknowledged waypoint also cancels its close action")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces);intent.cancelRequest()
intent.acknowledgeGPS(marketPoint)
check(intent.take()==nil,"expired or rejected request does not accept a late ACK as travel intent")
intent.preview(marketPoint)
check(intent.discardStaleGPS(in:[updatedMarket]) && intent.requestPreview(in:[updatedMarket])==nil,"moved preview must be opened again before a command")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces)
check(intent.discardStaleGPS(in:[otherPoint]),"current snapshot invalidates pending archived GPS")
intent.acknowledgeGPS(marketPoint)
check(intent.take()==nil,"late ACK cannot resurrect an archived pending point")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces);intent.clear();intent.acknowledgeGPS(marketPoint)
check(intent.take()==nil,"clearing or invalidating a session drops pending GPS")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces);intent.acknowledgeGPS(marketPoint);intent.preview(otherPoint)
check(intent.take()==nil,"browsing another point never replays a previously confirmed destination")
intent.preview(marketPoint);_=intent.requestPreview(in:previewPlaces);intent.personal(SIMD2(10,20));intent.acknowledgeGPS(marketPoint)
check(intent.hasPersonal && intent.take() == .personal(SIMD2(10,20)),"new personal marker replaces a pending GPS and stale ACK")
intent.personal(SIMD2(10,20));intent.preview(marketPoint);intent.acknowledgeGPS(marketPoint)
check(intent.hasPersonal && intent.selection==nil,"browsing does not replace existing personal waypoint")
_=intent.requestPreview(in:previewPlaces);intent.acknowledgeGPS(marketPoint)
check(!intent.hasPersonal && intent.take() == .gps(8),"explicit acknowledged GPS replaces the personal waypoint")
intent.personal(SIMD2(Float.nan,20));check(intent.take()==nil,"nonfinite map position rejected")
check(BarvikhaMapIntent.cell(SIMD2(3000,3000))==255 && BarvikhaMapIntent.cell(SIMD2(-3000,-3000))==0,"boundary cells stay inside grid")
check(BarvikhaMapIntent.cell(SIMD2(3001,0))==nil,"outside map rejected before integer conversion")
check(BarvikhaMapIntent.command(point:SIMD3(-32,2717,4.05))=="/bvmapclosed 0 -32.000 2717.000 4.050","personal marker wire uses POSIX decimals")
check(BarvikhaMapIntent.command(point:SIMD3(0,0,Float.infinity))==nil,"nonfinite marker height never sent")
// END GPS PREVIEW CHECKS
// BEGIN GPS FAVORITES CHECKS
var favorites=BarvikhaGPSFavorites()
let existingGPS=BarvikhaPlace(id:8,category:4,name:"Автосалон",x:-32,y:2717,z:4.05)
let nearbyGPS=BarvikhaPlace(id:4,category:2,name:"Автовокзал",x:1,y:2,z:3)
let movedGPS=BarvikhaPlace(id:8,category:4,name:"Автосалон",x:-31,y:2718,z:4.05)
check(existingGPS.displayTitle=="#8 · Автосалон","GPS result visibly exposes its stable server ID")
check(favorites.toggle(9,in:[existingGPS]) == .unavailable && favorites.ids.isEmpty,"unpublished point cannot be favorited")
check(favorites.toggle(8,in:[existingGPS,nearbyGPS]) == .added && favorites.toggle(4,in:[existingGPS,nearbyGPS]) == .added,"favorites add only actual catalogue points")
check(favorites.rows(in:[nearbyGPS,movedGPS]) == [movedGPS,nearbyGPS],"favorites follow current server coordinates and retain addition order")
favorites.retain(in:[nearbyGPS])
check(favorites.ids == [4] && favorites.rows(in:[nearbyGPS,movedGPS]) == [nearbyGPS],"a removed point stays unstarred even if ID later reappears")
check(favorites.toggle(4,in:[nearbyGPS]) == .removed && favorites.ids.isEmpty,"star toggles off without affecting selection")
let manyGPS=(1...13).map{BarvikhaPlace(id:$0,category:4,name:"Точка",x:0,y:0,z:0)}
for point in manyGPS.prefix(12){precondition(favorites.toggle(point.id,in:manyGPS) == .added)}
check(favorites.toggle(13,in:manyGPS) == .limit && favorites.ids.count==12,"quick-access section has a bounded size")
var favoritesIntent=BarvikhaMapIntent()
favoritesIntent.preview(existingGPS);_=favoritesIntent.requestPreview(in:[existingGPS]);favoritesIntent.acknowledgeGPS(existingGPS)
check(favoritesIntent.discardStaleGPS(in:[nearbyGPS]) && favoritesIntent.take()==nil,"removed GPS selection cannot request a map-close action")
favoritesIntent.personal(SIMD2(10,20))
check(!favoritesIntent.discardStaleGPS(in:[]) && favoritesIntent.take() == .personal(SIMD2(10,20)),"GPS changes do not alter a personal map marker")
let gpsSession=BarvikhaClientState()
func acceptGPS(_ state:BarvikhaClientState,_ revision:Int){
    _=state.consume("~BVU2~NB|\\(revision)|1")
    _=state.consume("~BVU2~N|\\(revision)|8|4|-32|2717|4.05|41")
    _=state.consume("~BVU2~NE|\\(revision)|0")
}
acceptGPS(gpsSession,1)
check(gpsSession.toggleFavorite(8) == .added,"favorite uses the committed server catalogue")
_=gpsSession.consume("~BVU2~NB|2|1")
check(gpsSession.consume("~BVU2~NE|2|0")==nil && gpsSession.favorites.ids == [8],"incomplete snapshot leaves the current catalogue and favorites untouched")
_=gpsSession.consume("~BVU2~NB|3|0")
_=gpsSession.consume("~BVU2~NE|3|0")
check(gpsSession.favorites.ids.isEmpty && gpsSession.places.isEmpty,"complete empty snapshot removes unavailable favorites")
acceptGPS(gpsSession,1)
check(gpsSession.places.isEmpty && gpsSession.toggleFavorite(8) == .unavailable,"stale snapshot cannot resurrect a removed GPS row")
acceptGPS(gpsSession,4)
check(gpsSession.toggleFavorite(8) == .added,"newer live snapshot can be used again")
gpsSession.reset()
acceptGPS(gpsSession,1)
check(gpsSession.favorites.ids.isEmpty && gpsSession.places.first?.id==8,"new connection accepts new revision but does not inherit stars")
// END GPS FAVORITES CHECKS
// BEGIN GPS QUICK ACCESS CHECKS
let quickPlaces=(1...10).map{BarvikhaPlace(id:$0,category:4,name:"Точка",x:Float($0),y:0,z:Float($0)*100)}
let quickExisting=quickPlaces[0],quickMoved=BarvikhaPlace(id:1,category:4,name:"Другая позиция",x:20,y:12,z:999)
var quick=BarvikhaGPSQuickAccess()
quick.recordConfirmedChoice(quickMoved,in:quickPlaces)
check(quick.recentIDs.isEmpty,"changed or absent point is not saved from a stale ACK")
for point in quickPlaces{quick.recordConfirmedChoice(point,in:quickPlaces)}
check(quick.recentIDs == [10,9,8,7,6,5],"recent GPS is newest-first with six entries")
quick.recordConfirmedChoice(quickPlaces[5],in:quickPlaces)
check(quick.recentIDs == [6,10,9,8,7,5],"reselecting a recent GPS moves it to the top without duplicating")
quick.recordConfirmedChoice(quickExisting,in:quickPlaces)
var liveQuick=quickPlaces
liveQuick[0]=quickMoved
check(quick.recent(in:liveQuick).first==quickMoved,"recent row resolves new coordinates from live GPS, not cached coordinates")
quick.retain(in:Array(quickPlaces.dropFirst()))
check(!quick.recentIDs.contains(1) && !quick.recent(in:quickPlaces).contains(quickExisting),"removed GPS is pruned rather than resurrected")
let ties=[BarvikhaPlace(id:3,category:4,name:"Ближняя",x:1,y:0,z:500),BarvikhaPlace(id:2,category:4,name:"Ближняя",x:-1,y:0,z:-5)]
check(BarvikhaGPSQuickAccess.nearby(in:ties,from:.zero).map(\\.id)==[2,3],"nearest compares straight-line map distance and uses stable ID on ties")
check(BarvikhaGPSQuickAccess.nearby(in:quickPlaces,from:SIMD2(9,0)).map(\\.id)==[9,8,10,7,6,5],"nearest limits and sorts current live points from player location")
check(BarvikhaGPSQuickAccess.nearby(in:quickPlaces,from:SIMD2(.nan,0)).isEmpty,"invalid player location cannot rank GPS")
var quickIntent=BarvikhaMapIntent()
check(!quickIntent.acknowledgeGPS(quickExisting),"automatic server waypoint creates no history event")
quickIntent.preview(quickExisting)
check(!quickIntent.acknowledgeGPS(quickExisting),"browsing any quick access row alone does not record history")
_=quickIntent.requestPreview(in:quickPlaces)
check(!quickIntent.acknowledgeGPS(quickPlaces[1]) && quickIntent.acknowledgeGPS(quickExisting) && !quickIntent.acknowledgeGPS(quickExisting),"only matching accepted preview reports one history event")
let explicitGPS=try { () throws -> BarvikhaPlace in
    guard let point=gpsSession.places.first else{throw CocoaError(.fileReadUnknown)}
    return point
}()
gpsSession.recordConfirmedGPSChoice(explicitGPS)
check(gpsSession.quickGPS.recentIDs==[8],"recent history saved under the active catalogue")
_=gpsSession.consume("~BVU2~NB|2|0")
_=gpsSession.consume("~BVU2~NE|2|0")
check(gpsSession.quickGPS.recentIDs.isEmpty,"complete catalogue archive clears recent ID")
acceptGPS(gpsSession,3)
gpsSession.recordConfirmedGPSChoice(explicitGPS)
gpsSession.reset()
check(gpsSession.quickGPS.recentIDs.isEmpty,"reconnect does not leak recent routes to the next session")
// END GPS QUICK ACCESS CHECKS
// BEGIN GPS MARKER FILTER CHECKS
let markerSnapshots:[[String]]=MARKER_SNAPSHOTS
let markerState=BarvikhaClientState()
func filteredGPS(_ filter:BarvikhaGPSFilter,_ query:String="")->[BarvikhaPlace]{
    BarvikhaPlace.catalogue(markerState.places,query:query,filter:filter).flatMap{$0.places}
}
for line in markerSnapshots[0]{_=markerState.consume(line)}
let house=filteredGPS(.houses)
check(house.count==1 && house[0].id==1001 && house[0].category==4 && house[0].name.hasPrefix("Дом: "),"real published house uses dedicated filter without reassigning ID or category")
check(filteredGPS(.businesses).isEmpty && filteredGPS(.all).count==9,"All still contains the eight built-ins and the house")
check(filteredGPS(.houses,"GPS 1001")==house && filteredGPS(.businesses,"1001").isEmpty,"exact ID search stays inside selected marker kind")
check(filteredGPS(.houses,"тестовый")==house,"case-insensitive name search is combined with the filter")
check(markerState.toggleFavorite(1001) == .added && markerState.favorites.rows(in:markerState.places)==house,"published filtered row can be favorited")
_=filteredGPS(.businesses)
check(markerState.favorites.ids==[1001] && markerState.places.count==9,"switching filters never mutates stars or snapshot")
for line in markerSnapshots[1]{_=markerState.consume(line)}
check(filteredGPS(.houses).isEmpty && markerState.favorites.ids.isEmpty && filteredGPS(.all).count==8,"new real archive snapshot removes house from filter and favorites")
for line in markerSnapshots[0]{_=markerState.consume(line)}
check(filteredGPS(.houses).isEmpty && markerState.toggleFavorite(1001) == .unavailable,"replayed publication cannot revive archived points")
for line in markerSnapshots[2]{_=markerState.consume(line)}
let business=filteredGPS(.businesses)
check(business.count==1 && business[0].id==1002 && business[0].category==4 && business[0].name.hasPrefix("Бизнес: "),"real published business uses new snapshot and existing category")
check(filteredGPS(.houses).isEmpty && filteredGPS(.all,"#1002")==business,"clear filter preserves exact ID search and archives")
let lookalikes=[
    BarvikhaPlace(id:8,category:4,name:"Дом: Старый",x:0,y:0,z:0),
    BarvikhaPlace(id:1501,category:1,name:"Дом: С другой категорией",x:0,y:0,z:0),
    BarvikhaPlace(id:1502,category:4,name:"Мой Бизнес: Не метка",x:0,y:0,z:0),
    BarvikhaPlace(id:1503,category:4,name:"Бизнес:   ",x:0,y:0,z:0),
    BarvikhaPlace(id:1504,category:4,name:"дом: Не серверный префикс",x:0,y:0,z:0),
    BarvikhaPlace(id:1505,category:4,name:"Бизнес:Нет пробела",x:0,y:0,z:0)
]
check(BarvikhaPlace.catalogue(lookalikes,query:"",filter:.houses).isEmpty && BarvikhaPlace.catalogue(lookalikes,query:"",filter:.businesses).isEmpty,"filter rejects low IDs, wrong categories, malformed or incidental labels")
check(BarvikhaPlace.catalogue(lookalikes,query:"").flatMap{$0.places}.count==lookalikes.count,"classification does not remove anything from All")
// END GPS MARKER FILTER CHECKS
// BEGIN PHONE ACTION CHECKS
let phoneState=BarvikhaClientState()
check(!phoneState.phoneSupported && phoneState.consume("~BVU2~P|0")==nil && phoneState.consume("~BVU2~P|1|extra")==nil,"old server and malformed capabilities cannot enable phone apps")
if case .phoneSupport?=phoneState.consume("~BVU2~P|1"){
    check(phoneState.phoneSupported && phoneState.consume("~BVU2~P|1")==nil,"authenticated capability opens once per session")
}else{preconditionFailure("missing capability event")}
check(!phoneState.compassCharm && phoneState.consume("~BVU2~CH|2")==nil && phoneState.consume("~BVU2~CH|1|extra")==nil,"invalid charm frames are ignored")
if case .phoneCharm(true)?=phoneState.consume("~BVU2~CH|1"){check(phoneState.compassCharm,"server equips phone accessory")}
else{preconditionFailure("missing charm update")}
if case .phoneCharm(false)?=phoneState.consume("~BVU2~CH|0"){check(!phoneState.compassCharm,"server expiry removes charm from the open panel")}
else{preconditionFailure("missing charm removal")}
_=phoneState.consume("~BVU2~CH|1")
let sim=BarvikhaItem(id:6,quantity:1,name:"SIM")
let device=BarvikhaItem(id:7,quantity:1,name:"Телефон")
check(sim.usable(phoneSupported:phoneState.phoneSupported) && device.usable(phoneSupported:true),"phone inventory actions require the capability")
phoneState.reset()
check(!phoneState.compassCharm && phoneState.consume("~BVU2~CH|1")==nil,"charm cannot leak across connections or before phone capability")
check(!phoneState.phoneSupported && !sim.usable(phoneSupported:false) && !device.usable(phoneSupported:false),"reconnect clears capability and legacy item actions")
check(BarvikhaPhonePage.home.apps.contains(.missed) && BarvikhaPhoneApp.missed.compose()=="/phone missed" && !BarvikhaPhoneApp.missed.needsNumber,"missed calls opens private game history, never auto-dials")
check(BarvikhaPhonePage.home.apps.contains(.contacts) && BarvikhaPhoneApp.contacts.compose()=="/phone contacts" && !BarvikhaPhoneApp.contacts.needsNumber,"in-game contacts open server-owned address book without device contact access")
check(BarvikhaPhoneApp.account.command=="/phone" && BarvikhaPhoneApp.inbox.command=="/phone inbox" && BarvikhaPhoneApp.shop.command=="/simshop","phone launcher routes to existing server dialogs")
check(BarvikhaPhoneApp.accept.command=="/phone answer" && BarvikhaPhoneApp.decline.command=="/phone decline" && BarvikhaPhoneApp.hangup.command=="/phone hangup","fixed call controls use exact commands")
check(BarvikhaPhoneApp.call.compose(number:" 012345 ")=="/phone call 012345","phone number preserves leading zero")
check(["1234","1234567","12 345","１２３４５","1;234"].allSatisfy{BarvikhaPhoneApp.call.compose(number:$0)==nil},"reject unsupported number shapes")
check(BarvikhaPhoneApp.write.compose(number:"12345",text:" Привет! ")=="/sms 12345 Привет!","Cyrillic SMS composes exact command")
check(BarvikhaPhoneApp.conversation.compose(text:"Алло")=="/pchat Алло","conversation is a text command, not audio")
check(BarvikhaPhoneApp.write.compose(number:"12345",text:"abc\\nxyz")==nil && BarvikhaPhoneApp.conversation.compose(text:"🙂")==nil,"no control-line injection or unmappable input")
check(BarvikhaPhoneApp.conversation.compose(text:String(repeating:"Ж",count:80)) != nil && BarvikhaPhoneApp.conversation.compose(text:String(repeating:"Ж",count:81))==nil,"CP1251 text length uses bytes and server limit")
check(BarvikhaPhonePage.home.apps.contains(.sim) && !BarvikhaPhonePage.home.apps.contains(.topUp),"home exposes one SIM shortcut without duplicating actions")
check(BarvikhaPhoneApp.sim.localPage == .sim && BarvikhaPhoneApp.sim.command==nil && BarvikhaPhoneApp.backToPhone.localPage == .home && BarvikhaPhoneApp.backToPhone.command==nil,"switching pages never dispatches a command")
check(BarvikhaPhonePage.sim.apps==[.account,.shop,.insertSIM,.ejectSIM,.topUp,.backToPhone],"SIM management page contains every intended action in order")
check(BarvikhaPhoneApp.insertSIM.command=="/phone insert" && BarvikhaPhoneApp.ejectSIM.command=="/phone eject","SIM actions use established server commands")
check(BarvikhaPhoneApp.topUp.command==nil && BarvikhaPhoneApp.topUp.needsAmount,"top-up first asks for an amount")
check(BarvikhaPhoneApp.topUp.compose(amount:" 001 ")=="/phone topup 1" && BarvikhaPhoneApp.topUp.compose(amount:"10000")=="/phone topup 10000","valid bounds request server confirmation")
check(["","0","10001","-1","1.5","+100","1 0","١٠","10000\\n1"].allSatisfy{BarvikhaPhoneApp.topUp.compose(amount:$0)==nil},"reject invalid amounts and command injection")
let normalPhone=BarvikhaPhoneGrid(width:224,height:220,count:9)
let compactPhone=BarvikhaPhoneGrid(width:130,height:96,count:6)
check(normalPhone.columns==3 && normalPhone.rows==3 && normalPhone.tileHeight>=44 && normalPhone.contentHeight<=220,"wide layout keeps all normal apps visible")
check(compactPhone.columns==2 && compactPhone.rows==3 && compactPhone.tileWidth>=44 && compactPhone.tileHeight==44 && compactPhone.contentHeight>96,"compact layout scrolls instead of shrinking taps")
// END PHONE ACTION CHECKS
// BEGIN PAUSE ACTION CHECKS
check(BarvikhaPauseShortcut.bank.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:true)=="/bank","pause Bank goes through the existing server command")
check(BarvikhaPauseShortcut.vip.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:true)=="/vipmenu","pause VIP goes through the existing server command")
check(BarvikhaPauseShortcut.bank.command(openedGeneration:7,currentGeneration:8,playable:true,uncovered:true)==nil,"reconnect drops the previous pause action")
check(BarvikhaPauseShortcut.vip.command(openedGeneration:7,currentGeneration:7,playable:false,uncovered:true)==nil,"disconnected session never dispatches")
check(BarvikhaPauseShortcut.bank.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:false)==nil,"a modal must finish dismissing before dispatch")
check(BarvikhaPauseShortcut.profilePair==[.bank,.vip],"new long labels do not crowd the Bank/VIP pair")
check(BarvikhaPauseShortcut.quests.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:true)=="/quests","tasks go through the server-owned quest menu")
check(BarvikhaPauseShortcut.journal.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:true)=="/journal","same server journal accessed from pause")
check(BarvikhaPauseShortcut.help.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:true)=="/help","ordinary help remains separately available")
for action in [BarvikhaPauseShortcut.quests,.journal,.help] {
    check(action.command(openedGeneration:7,currentGeneration:8,playable:true,uncovered:true)==nil,"online menu for a stale generation is blocked")
    check(action.command(openedGeneration:7,currentGeneration:7,playable:false,uncovered:true)==nil,"online menu is blocked when no longer playable")
    check(action.command(openedGeneration:7,currentGeneration:7,playable:true,uncovered:false)==nil,"online menu dispatch waits for the game screen")
}
var pauseTransition=BarvikhaPauseTransition()
check(pauseTransition.begin() && pauseTransition.finishing && !pauseTransition.begin(),"two taps start only one pause transition")
let journalStatus=String(repeating:"Длинное описание текущего задания. ",count:20)
let journal=NativeSAMPServerUI.Dialog(id:4550,style:.headers,title:"Журнал дел",button1:"Открыть",button2:"Закрыть",
    message:"Раздел\\tСостояние\\nРабота\\t"+journalStatus+"\\nПервые шаги\\tЦель\\nНавигатор GPS\\tНе выбран")
check(journal.rows.count==3 && journal.rows[0].hasSuffix(journalStatus),"long Cyrillic details are distinct from actionable row index")
check(try NativeSAMPTextCodec.encode(journalStatus,maxBytes:2048).count>255,"the long Cyrillic row uses actual CP1251 bytes")
let reply=try NativeSAMPProtocol.rpc(NativeSAMPServerUI.dialogResponse(journal,accepted:true,selectedRow:0))
var replyReader=try NativeSAMPProtocol.Reader(reply.data,bits:reply.bits)
let journalID=try replyReader.integer(2),journalAccepted=try replyReader.integer(1),journalRow=try replyReader.integer(2)
let sentLabel=try replyReader.text8()
check(reply.id==62 && journalID==4550 && journalAccepted==1 && journalRow==0 && sentLabel=="Работа" && replyReader.remaining==0,
    "unchanged legacy reply sends index and only the short column, never the long description")
// END PAUSE ACTION CHECKS
// Actual SCL2 decoder/height query used by map closure, with synthetic floors.
var cell=Data()
func u32(_ value:UInt32){var le=value.littleEndian;withUnsafeBytes(of:&le){cell.append(contentsOf:$0)}}
func f32(_ value:Float){u32(value.bitPattern)}
u32(0x324c4353);u32(6);u32(2);u32(0)
for z in [Float(3),Float(12)]{for p in [SIMD2<Float>(-2,-2),SIMD2<Float>(2,-2),SIMD2<Float>(0,2)]{f32(p.x);f32(p.y);f32(z)}}
for index in [UInt32(0),1,2,3,4,5]{u32(index)}
let collision=try WorldCollision(data:cell)
check(collision.height(x:0,y:0,near:1400,maxDrop:1450)==12,"marker picks upper physical surface from decoded installed collision format")
check(collision.height(x:10,y:10,near:1400,maxDrop:1450)==nil,"empty map tile does not invent a floor")
let report:[String:Any]=["status":"PASS","checks":checks,"scope":"Actual Swift money/UI-state/pickup codecs, GPS search, favorites and house/business filters, GPS preview/confirmation, map selection, pause/phone action policy and SCL2 decoder; real Pawn VM metadata fixtures, synthetic floor fixture. No UIKit rendering, Metal or physical iPhone test."]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[1]));print("Stage2 native checks:",checks)
'''.replace('FRAMES',json.dumps(frames,ensure_ascii=True)).replace('MARKER_SNAPSHOTS',json.dumps(marker_snapshots,ensure_ascii=True))
    dest=output/'main.swift';dest.write_text(main,encoding='utf-8');exe=output/'check-stage2'
    subprocess.run(['xcrun','swiftc','-swift-version','5',*sources,str(dest.resolve()),'-o',str(exe.resolve())],check=True)
    subprocess.run([str(exe.resolve()),str((output/'stage2-native-validation.json').resolve())],check=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('engine',type=Path);p.add_argument('output',type=Path);a=p.parse_args();run(a.engine,a.output)
