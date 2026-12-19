// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Only a deliberate selection made during this visit may request a prompt.
/// Server waypoint ACKs and reopening an unchanged map are not new selections.
struct BarvikhaMapIntent {
    enum Selection:Equatable {case gps(Int),personal(SIMD2<Float>)}
    private(set) var selection:Selection?
    private(set) var previewedPlace:BarvikhaPlace?
    private(set) var awaitingGPS:BarvikhaPlace?
    private(set) var hasPersonal=false

    /// Browsing a different point cannot retain an earlier map-close action,
    /// but it must not replace or clear the actual on-map waypoint.
    mutating func preview(_ place:BarvikhaPlace){
        selection=nil;awaitingGPS=nil;previewedPlace=place
    }
    mutating func cancelPreview(){previewedPlace=nil}
    mutating func requestPreview(in places:[BarvikhaPlace])->Int? {
        guard let place=previewedPlace else{return nil}
        previewedPlace=nil
        guard place.id>0,places.contains(place) else{return nil}
        awaitingGPS=place;return place.id
    }
    mutating func cancelRequest(){awaitingGPS=nil}
    @discardableResult mutating func acknowledgeGPS(_ place:BarvikhaPlace?)->Bool {
        if case .gps(let id)?=selection,place?.id != id {selection=nil}
        guard let place,awaitingGPS==place else{return false}
        awaitingGPS=nil;hasPersonal=false;selection = .gps(place.id)
        return true
    }
    mutating func personal(_ point:SIMD2<Float>){
        clear()
        guard Self.cell(point) != nil else{return}
        selection = .personal(point);hasPersonal=true
    }
    mutating func clear(){selection=nil;previewedPlace=nil;awaitingGPS=nil;hasPersonal=false}
    /// Reject a changed preview/request rather than quietly acting on moved
    /// coordinates. An acknowledged GPS can still follow the live catalogue.
    mutating func discardStaleGPS(in places:[BarvikhaPlace])->Bool {
        var discarded=false
        if let place=previewedPlace,!places.contains(place){previewedPlace=nil;discarded=true}
        if let place=awaitingGPS,!places.contains(place){awaitingGPS=nil;discarded=true}
        if case .gps(let id)?=selection,!places.contains(where:{$0.id==id}){selection=nil;discarded=true}
        return discarded
    }
    mutating func take()->Selection?{defer{clear()};return selection}
    static func cell(_ point:SIMD2<Float>)->Int? {
        guard point.x.isFinite,point.y.isFinite,abs(point.x)<=3000,abs(point.y)<=3000 else{return nil}
        let x=max(0,min(15,Int(floor((point.x+3000)/375)))),y=max(0,min(15,Int(floor((point.y+3000)/375))))
        return y*16+x
    }
    static func command(point:SIMD3<Float>)->String? {
        guard cell(SIMD2(point.x,point.y)) != nil,point.z.isFinite,point.z >= -50,point.z<=1500 else{return nil}
        return String(format:"/bvmapclosed 0 %.3f %.3f %.3f",locale:Locale(identifier:"en_US_POSIX"),point.x,point.y,point.z)
    }
}
