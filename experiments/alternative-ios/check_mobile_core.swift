// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:root.appendingPathComponent("game/native/models/animations.clips.bin")))!
let definitions=try NativeFootAnimationDefinitions(data:Data(contentsOf:root.appendingPathComponent("game/world/peds.json")))
let index=try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("game/native/models/index.json"))) as! [String:Any]
let names=Set((index["peds"] as! [String:String]).values)
var rows=[[String:Any]]()
for name in names.sorted() {
    let data=try Data(contentsOf:root.appendingPathComponent("game/native/models/"+name+".skel.bin"))
    let count=Int(data[4])|Int(data[5])<<8|Int(data[6])<<16|Int(data[7])<<24
    guard let actor=NativeSkeletalActor(data:data,vertexCount:count,device:MTLDevice()) else{fatalError("Actual SKN1 decoder rejected "+name)}
    for phase in ["idle","walk","run"] {
        let style=definitions.style(model:name,library:library).usingOriginalPlayerTiming(true)
        let animator=NativeFootAnimation(library:library,style:style,random:{0.37})
        var low=SIMD3<Float>(repeating:Float.greatestFiniteMagnitude),high = -low
        for step in 0..<180 {
            var input=NativeFootAnimation.Input()
            input.ratio=phase=="idle" ? 0:phase=="walk" ? 0.5:1
            input.sprint=phase=="run"
            let frame=animator.update(delta:1.0/60,input:input)
            if step%15==0 {
                let pose=actor.originalPose(blends:frame.blends,library:library,aim:frame.aim,hiddenBones:frame.hiddenBones,
                    figurePitch:frame.figurePitch,figureRoll:frame.figureRoll,legBend:frame.legBend)
                for point in actor.positions(pose:pose){low=simd_min(low,point);high=simd_max(high,point)}
            }
        }
        let height=high.z-low.z
        precondition(height>1.2 && height<2.8,"Pedestrian is sideways: "+name+"/"+phase)
        precondition(abs(low.z)<0.45,"Pedestrian feet float: "+name+"/"+phase+" z="+String(low.z))
        rows.append(["model":name,"phase":phase,"minimum":[low.x,low.y,low.z],"maximum":[high.x,high.y,high.z]])
    }
}
let owner=CameraOwner();owner.gameCamera.setInstalledWorldProfile(true)
owner.gameCamera.setDirection(heading:owner.heading,pitch:0)
owner.dragMobileLook(CGPoint(x:45,y:12),viewportHeight:390)
precondition(abs(owner.heading-1.2)>0.1,"Foot swipe did not orbit")
precondition(owner.actorHeading==1.2,"Looking moved the character heading")
owner.driving=true;let heading=owner.heading
let car=NativeGameCamera.Vehicle(position:SIMD3(7,20,5),forward:SIMD3(0,1,0),right:SIMD3(1,0,0),bounds:.init(maxX:1,minY:-2,maxZ:1.5))
owner.gameCamera.beginVehicle()
for i in 0..<90 {_ = owner.gameCamera.followVehicle(car,delta:1.0/60,nowMilliseconds:Double(i)*1000/60)}
let before=owner.gameCamera.followVehicle(car,delta:1.0/60,nowMilliseconds:1500)!
owner.dragMobileLook(CGPoint(x:100,y:0),viewportHeight:390)
let after=owner.gameCamera.followVehicle(car,delta:1.0/60,nowMilliseconds:1517)!
precondition(owner.heading==heading,"Vehicle heading changed when looking")
precondition(simd_distance(before.source,after.source)>0.05,"Vehicle swipe did not move camera")
let report:[String:Any]=["status":"PASS","scope":"Actual Swift pose/animation/camera CPU code with inert Metal allocation adapter; no GPU, UIKit multi-touch or physical iPhone test",
    "models":rows,"vehicleLookKeepsHeading":true,"footLookKeepsActorHeading":true]
try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys,.prettyPrinted]).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
print("PASS native Barvikha idle/walk/run floor/orientation and independent mobile camera")
