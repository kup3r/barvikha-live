// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Only consume inside server RPC93, never inside player chat RPC101.
/// Inventory snapshots commit at E, so incomplete/reordered/stale rows cannot
/// become actionable items. The server still owns every item and permission.
struct BarvikhaItem:Equatable {
    let id:Int,quantity:Int,name:String
    var symbol:String {switch id {case 1:return "takeoutbag.and.cup.and.straw.fill";case 2:return "shippingbox";case 3:return "shippingbox.fill";case 4:return "envelope.fill";case 5:return "wrench.and.screwdriver.fill";case 6:return "simcard.fill";case 7:return "iphone";default:return "cube.box"}}
    func usable(phoneSupported:Bool)->Bool{id==1 || (phoneSupported && (id==6 || id==7))}
}
struct BarvikhaInventory:Equatable {let token:Int,capacity:Int,items:[BarvikhaItem]}
enum BarvikhaGPSFilter:Int,CaseIterable {
    case all,houses,businesses
    var title:String{
        switch self{case .all:return "Все";case .houses:return "Дома";case .businesses:return "Бизнес"}
    }
    var placeholder:String{
        switch self{case .all:return "Место, категория или №";case .houses:return "Название дома или №";case .businesses:return "Название бизнеса или №"}
    }
    var emptyText:String{
        switch self{case .all:return "Нет точек GPS.";case .houses:return "Нет опубликованных домов.";case .businesses:return "Нет опубликованных бизнесов."}
    }
    func includes(_ place:BarvikhaPlace)->Bool{self == .all || place.publishedMarkerKind==self}
}
struct BarvikhaPlace:Equatable {
    let id:Int,category:Int,name:String,x:Float,y:Float,z:Float
    static let categories=["Важные места","Организации","Транспорт","Работы","Услуги"]
    var displayTitle:String{"#\(id) · \(name)"}
    struct Group {let category:Int,places:[BarvikhaPlace]}
    /// Legacy NAV has no type field. Only the published-marker namespace and
    /// exact server label are compatible with the house/business filters.
    var publishedMarkerKind:BarvikhaGPSFilter?{
        guard category==4,(1001...2_000_000_000).contains(id)else{return nil}
        for (prefix,kind) in [("Дом: ",BarvikhaGPSFilter.houses),("Бизнес: ",.businesses)] {
            if name.hasPrefix(prefix),!name.dropFirst(prefix.count).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return kind}
        }
        return nil
    }
    private static func normalize(_ value:String)->String {
        value.lowercased().replacingOccurrences(of:"ё",with:"е")
    }
    /// Display projection only; never reassign an ID or infer a missing point.
    static func catalogue(_ places:[BarvikhaPlace],query:String,filter:BarvikhaGPSFilter = .all)->[Group] {
        var terms=normalize(query).split(whereSeparator:{ $0.isWhitespace }).map(String.init)
        func gpsID(_ term:String)->Int? {
            let number=term.hasPrefix("gps") ? String(term.dropFirst(3)):term
            return Int(number.trimmingCharacters(in:CharacterSet(charactersIn:"#№")))
        }
        if terms.contains(where:{gpsID($0) != nil}) {terms.removeAll{$0=="gps" || $0=="#" || $0=="№"}}
        return categories.indices.compactMap { category in
            let title=normalize(categories[category])
            let rows=places.filter { place in
                guard place.category==category,filter.includes(place)else{return false}
                let name=normalize(place.name)
                return terms.allSatisfy { term in
                    if let id=gpsID(term) {return place.id==id}
                    return name.contains(term) || title.contains(term)
                }
            }
            return (filter == .all && terms.isEmpty) || !rows.isEmpty ? Group(category:category,places:rows) : nil
        }
    }
}
/// Local preference for one connected session. Never stores coordinates.
struct BarvikhaGPSFavorites {
    enum Change:Equatable {case added,removed,unavailable,limit}
    static let maximum=12
    private(set) var ids=[Int]()

    func contains(_ id:Int)->Bool{ids.contains(id)}
    func rows(in places:[BarvikhaPlace])->[BarvikhaPlace] {
        ids.compactMap{id in places.first{$0.id==id}}
    }
    mutating func retain(in places:[BarvikhaPlace]) {
        let current=Set(places.map(\.id));ids.removeAll{!current.contains($0)}
    }
    mutating func toggle(_ id:Int,in places:[BarvikhaPlace])->Change {
        guard id>0,places.contains(where:{$0.id==id})else{return .unavailable}
        if let index=ids.firstIndex(of:id){ids.remove(at:index);return .removed}
        guard ids.count<Self.maximum else{return .limit}
        ids.append(id);return .added
    }
}
/// Quick access is local to the admitted gameplay session. Store only
/// stable IDs, resolve rows from the latest committed server catalogue.
struct BarvikhaGPSQuickAccess {
    static let maximum=6
    private(set) var recentIDs=[Int]()

    mutating func recordConfirmedChoice(_ place:BarvikhaPlace,in places:[BarvikhaPlace]){
        guard place.id>0,places.contains(place) else{return}
        recentIDs.removeAll{$0==place.id}
        recentIDs.insert(place.id,at:0)
        if recentIDs.count>Self.maximum{recentIDs.removeLast(recentIDs.count-Self.maximum)}
    }
    mutating func retain(in places:[BarvikhaPlace]){
        let valid=Set(places.map(\.id))
        recentIDs.removeAll{!valid.contains($0)}
    }
    func recent(in places:[BarvikhaPlace])->[BarvikhaPlace]{
        recentIDs.compactMap{id in places.first{$0.id==id}}
    }
    static func distance(_ place:BarvikhaPlace,from origin:SIMD2<Float>)->Float?{
        let dx=place.x-origin.x,dy=place.y-origin.y
        let distance=(dx*dx+dy*dy).squareRoot()
        return distance.isFinite ? distance : nil
    }
    static func nearby(in places:[BarvikhaPlace],from origin:SIMD2<Float>)->[BarvikhaPlace]{
        let ranked=places.compactMap{place -> (BarvikhaPlace,Float)? in
            guard place.id>0,let range=distance(place,from:origin)else{return nil}
            return (place,range)
        }.sorted{lhs,rhs in lhs.1==rhs.1 ? lhs.0.id<rhs.0.id : lhs.1<rhs.1}
        return ranked.prefix(maximum).map{$0.0}
    }
}
/// An on-screen distance is meaningful only for the exact server-acknowledged row.
struct BarvikhaRouteDistance {
    private(set) var confirmed:BarvikhaPlace?
    mutating func acknowledge(_ place:BarvikhaPlace?) { confirmed=place }
    mutating func retain(in places:[BarvikhaPlace]) {
        if let confirmed,!places.contains(confirmed) { self.confirmed=nil }
    }
    func range(from origin:SIMD2<Float>,visiblePin:SIMD2<Float>?)->String? {
        guard let place=confirmed,visiblePin==SIMD2(place.x,place.y),
              let metres=BarvikhaGPSQuickAccess.distance(place,from:origin),
              let rounded=Int(exactly:metres.rounded()) else{return nil}
        if rounded<1000 {return "\(rounded) м"}
        guard let tenths=Int(exactly:(metres/100).rounded()) else{return nil}
        return tenths%10==0 ? "\(tenths/10) км" : "\(tenths/10),\(tenths%10) км"
    }
}
final class BarvikhaClientState {
    static let prefix="~BVU2~"
    private(set) var inventory:BarvikhaInventory?
    private(set) var places=[BarvikhaPlace]()
    private(set) var routeDistance=BarvikhaRouteDistance()
    func suppressLocalPinRange(){routeDistance.acknowledge(nil)}
    private var activeWaypointID:Int?
    var activeWaypoint:BarvikhaPlace?{
        guard let id=activeWaypointID else{return nil}
        return places.first{$0.id==id}
    }
    private(set) var favorites=BarvikhaGPSFavorites()
    private(set) var quickGPS=BarvikhaGPSQuickAccess()
    func recordConfirmedGPSChoice(_ place:BarvikhaPlace){quickGPS.recordConfirmedChoice(place,in:places)}
    private var latestPlacesToken=0
    private(set) var phoneSupported=false,compassCharm=false
    func toggleFavorite(_ id:Int)->BarvikhaGPSFavorites.Change{favorites.toggle(id,in:places)}
    private var pending:(token:Int,capacity:Int,count:Int,open:Bool,items:[Int:BarvikhaItem])?
    private var nav:(token:Int,count:Int,places:[Int:BarvikhaPlace])?
    private(set) var latestInventoryToken=0
    enum Event {case inventory(BarvikhaInventory,open:Bool),places([BarvikhaPlace],open:Bool),waypoint(BarvikhaPlace?),phoneSupport,phoneCharm(Bool),closed}
    func reset(){routeDistance.acknowledge(nil);inventory=nil;places=[];activeWaypointID=nil;favorites=BarvikhaGPSFavorites();quickGPS=BarvikhaGPSQuickAccess();pending=nil;nav=nil;latestInventoryToken=0;latestPlacesToken=0;phoneSupported=false;compassCharm=false}
    private func hex(_ value:Substring)->String? {
        guard value.count<=160,value.count%2==0 else{return nil}
        let a=Array(value.utf8);var data=Data()
        for i in stride(from:0,to:a.count,by:2){guard let b=UInt8(String(bytes:a[i..<i+2],encoding:.ascii) ?? "",radix:16),b>=32,b != 127 else{return nil};data.append(b)}
        return String(data:data,encoding:.windowsCP1251)
    }
    func consume(_ line:String)->Event? {
        guard line.hasPrefix(Self.prefix),line.utf8.count<=240 else{return nil}
        let p=line.dropFirst(Self.prefix.count).split(separator:"|",omittingEmptySubsequences:false)
        guard let kind=p.first else{return nil}
        func integer(_ i:Int)->Int? {guard p.indices.contains(i),let n=Int(p[i]),n>=0,n<=2_000_000_000 else{return nil};return n}
        switch kind {
        case "P":
            guard p.count==2,p[1]=="1",!phoneSupported else{return nil}
            phoneSupported=true;return .phoneSupport
        case "CH":
            guard phoneSupported,p.count==2,p[1]=="0" || p[1]=="1" else{return nil}
            let shown=p[1]=="1"
            guard shown != compassCharm else{return nil}
            compassCharm=shown;return .phoneCharm(shown)
        case "B":
            guard p.count==5,let t=integer(1),t>latestInventoryToken,let cap=integer(2),(1...48).contains(cap),let count=integer(3),count<=cap,let open=integer(4),open<=1 else{return nil}
            pending=(t,cap,count,open==1,[:])
        case "I":
            guard p.count==6,let t=integer(1),var next=pending,next.token==t,let slot=integer(2),slot<next.count,next.items[slot]==nil,let id=integer(3),id>0,let qty=integer(4),(1...100).contains(qty),let name=hex(p[5]),!name.isEmpty else{return nil}
            next.items[slot]=BarvikhaItem(id:id,quantity:qty,name:name);pending=next
        case "E":
            guard p.count==2,let t=integer(1),let next=pending,next.token==t,next.items.count==next.count else{return nil}
            let rows=(0..<next.count).compactMap{next.items[$0]};guard Set(rows.map(\.id)).count==rows.count else{pending=nil;return nil}
            let value=BarvikhaInventory(token:t,capacity:next.capacity,items:rows);latestInventoryToken=t;inventory=value;pending=nil;return .inventory(value,open:next.open)
        case "NB":
            guard p.count==3,let t=integer(1),t>latestPlacesToken,t>(nav?.token ?? 0),let count=integer(2),count<=128 else{return nil};nav=(t,count,[:])
        case "N":
            guard p.count==8,let t=integer(1),var next=nav,next.token==t,next.places.count<next.count,let id=integer(2),id>0,let cat=integer(3),BarvikhaPlace.categories.indices.contains(cat),let x=Float(p[4]),let y=Float(p[5]),let z=Float(p[6]),[x,y,z].allSatisfy({$0.isFinite && abs($0)<10000}),let name=hex(p[7]),!name.isEmpty,next.places[id]==nil else{return nil}
            next.places[id]=BarvikhaPlace(id:id,category:cat,name:name,x:x,y:y,z:z);nav=next
        case "NE":
            guard p.count==3,let t=integer(1),let next=nav,next.token==t,next.places.count==next.count,let open=integer(2),open<=1 else{return nil}
            places=next.places.values.sorted{$0.id<$1.id};latestPlacesToken=t;nav=nil
            routeDistance.retain(in:places)
            if activeWaypoint==nil {activeWaypointID=nil}
            favorites.retain(in:places);quickGPS.retain(in:places);return .places(places,open:open==1)
        case "W":
            guard p.count==2,let id=integer(1) else{return nil}
            if id==0{routeDistance.acknowledge(nil);activeWaypointID=nil;return .waypoint(nil)}
            guard let place=places.first(where:{$0.id==id})else{return nil}
            activeWaypointID=id;routeDistance.acknowledge(place);return .waypoint(place)
        default:break
        }
        return nil
    }
}

/// Legacy standard money RPCs. Reset and signed deltas are ordered by RakNet.
enum BarvikhaMoneyRPC {
    static func amount(id:UInt8,data:Data,bits:Int,current:Int)throws->Int? {
        if id==20 {guard bits==0 else{throw NativeSAMPProtocol.Error.invalid};return 0}
        guard id==18 else{return nil}
        guard bits==32,data.count==4 else{throw NativeSAMPProtocol.Error.invalid}
        let raw=data.enumerated().reduce(UInt32(0)){$0 | UInt32($1.element)<<($1.offset*8)}
        let total=Int64(current)+Int64(Int32(bitPattern:raw))
        guard total>=Int64(Int32.min),total<=Int64(Int32.max)else{throw NativeSAMPProtocol.Error.invalid}
        return Int(total)
    }
}
