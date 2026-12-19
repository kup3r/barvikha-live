// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import simd

struct BarvikhaEntrancePickup {
    let id:UInt32,position:SIMD3<Float>
    enum Event {case create(BarvikhaEntrancePickup),destroy(UInt32)}
    static func decode(_ rpc:NativeSAMPProtocol.RPC)throws->Event? {
        guard rpc.id==95 || rpc.id==63 else{return nil}
        var r=try NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits)
        let id=try r.integer(4);guard id<4096 else{throw NativeSAMPProtocol.Error.invalid}
        if rpc.id==63{guard rpc.bits==32 else{throw NativeSAMPProtocol.Error.invalid};return .destroy(id)}
        guard rpc.bits==192 else{throw NativeSAMPProtocol.Error.invalid}
        let model=try r.integer(4);_ = try r.integer(4);let point=try r.vector()
        // The server's configured entrance arrow, without pretending to render
        // arbitrary GTA pickup models that are not in the installed profile.
        guard model==1318 else{return nil};return .create(.init(id:id,position:point))
    }
    static func collect(_ id:UInt32)->Data{var w=NativeSAMPProtocol.Writer();w.integer(id,size:4);return NativeSAMPProtocol.rpc(131,w)}
}
final class BarvikhaPickupOverlay:UIView {
    private var values=[UInt32:BarvikhaEntrancePickup](),labels=[UInt32:UIImageView]()
    private(set) var nearest:UInt32?
    override init(frame:CGRect){super.init(frame:frame);isUserInteractionEnabled=false}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    func reset(){values.removeAll();for v in labels.values{v.removeFromSuperview()};labels.removeAll();nearest=nil}
    func receive(_ event:BarvikhaEntrancePickup.Event){switch event{case .create(let value):guard values.count<64 || values[value.id] != nil else{return};values[value.id]=value
        case .destroy(let id):values.removeValue(forKey:id);labels.removeValue(forKey:id)?.removeFromSuperview();if nearest==id{nearest=nil}}}
    func update(player:SIMD3<Float>,matrix:simd_float4x4?,enabled:Bool){
        nearest=nil;var nearDistance:Float=3.4
        for (id,value) in values {
            let d=simd_distance(value.position,player)
            if enabled,d<nearDistance{nearest=id;nearDistance=d}
            let label:UIImageView
            if let current=labels[id]{label=current}else{label=UIImageView(image:BarvikhaTheme.symbol("arrow.down.circle.fill"));label.tintColor=BarvikhaTheme.red;label.backgroundColor=UIColor.black.withAlphaComponent(0.4);label.layer.cornerRadius=14;label.contentMode = .scaleAspectFit;labels[id]=label;addSubview(label)}
            guard enabled,d<70,let matrix,let point=BarvikhaNameTag.project(value.position+SIMD3(0,0,0.8),matrix:matrix)else{label.isHidden=true;continue}
            label.isHidden=false;label.frame=CGRect(x:CGFloat(point.x)*bounds.width-14,y:CGFloat(point.y)*bounds.height-14,width:28,height:28)
        }
    }
}
