import UIKit
import simd

struct BarvikhaNameTag {
    let id:String,name:String,point:SIMD2<Float>,health:Double
    static func project(_ point:SIMD3<Float>,matrix:simd_float4x4)->SIMD2<Float>? {
        let clip=matrix*SIMD4(point,1)
        guard clip.w.isFinite,clip.w>0.001 else{return nil}
        let p=SIMD3(clip.x,clip.y,clip.z)/clip.w
        guard p.x.isFinite,p.y.isFinite,p.z.isFinite,abs(p.x)<=1,abs(p.y)<=1,abs(p.z)<=1 else{return nil}
        return SIMD2((p.x+1)/2,(1-p.y)/2)
    }
}
/// Normal UIKit fonts include Cyrillic. This overlay never owns gameplay touches.
final class BarvikhaNameTagsView:UIView {
    private var labels:[String:UILabel]=[:]
    override init(frame:CGRect) {super.init(frame:frame);isUserInteractionEnabled=false;accessibilityElementsHidden=true}
    required init?(coder:NSCoder){fatalError("Programmatic name tags")}
    func update(_ tags:[BarvikhaNameTag]) {
        let present=Set(tags.map{$0.id})
        for key in Array(labels.keys) where !present.contains(key) {labels.removeValue(forKey:key)?.removeFromSuperview()}
        for tag in tags {
            let label:UILabel
            if let existing=labels[tag.id] {label=existing}
            else {
                label=UILabel();label.font = .systemFont(ofSize:12,weight:.semibold);label.textAlignment = .center
                label.textColor = .white;label.layer.shadowColor=UIColor.black.cgColor;label.layer.shadowOpacity=1
                label.layer.shadowRadius=2;label.layer.shadowOffset=CGSize(width:0,height:1)
                label.isUserInteractionEnabled=false;addSubview(label);labels[tag.id]=label
            }
            label.text="\(tag.name) (\(tag.id))";let width=min(bounds.width,CGFloat(280))
            label.frame=CGRect(x:CGFloat(tag.point.x)*bounds.width-width/2,y:CGFloat(tag.point.y)*bounds.height-22,width:width,height:21)
            label.textColor=tag.health>0 ? .white:.lightGray
        }
    }
}
