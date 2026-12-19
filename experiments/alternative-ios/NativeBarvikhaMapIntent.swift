// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Only a deliberate selection made during this visit may request a prompt.
/// Server waypoint ACKs and reopening an unchanged map are not new selections.
struct BarvikhaMapIntent {
    enum Selection:Equatable {case gps(Int),personal(SIMD2<Float>)}
    private(set) var selection:Selection?
    mutating func gps(_ id:Int){selection=id>0 ? .gps(id):nil}
    mutating func personal(_ point:SIMD2<Float>){selection=point.x.isFinite && point.y.isFinite && abs(point.x)<=3000 && abs(point.y)<=3000 ? .personal(point):nil}
    mutating func clear(){selection=nil}
    /// A removed server point cannot survive as a map-close action.
    mutating func discardMissingGPS(in places:[BarvikhaPlace])->Bool {
        guard case .gps(let id)?=selection,!places.contains(where:{$0.id==id})else{return false}
        selection=nil;return true
    }
    mutating func take()->Selection?{defer{selection=nil};return selection}
    var hasPersonal:Bool {if case .personal? = selection{return true};return false}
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
