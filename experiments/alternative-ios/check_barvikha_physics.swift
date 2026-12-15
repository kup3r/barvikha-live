// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
func runBarvikhaPhysicalCellCheck() throws {
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let metadata=try Data(contentsOf:root.appendingPathComponent("game/native/vehicles.physics.json"))
let data=try Data(contentsOf:root.appendingPathComponent("game/world/c136.col.bin"))
guard let ground=NativeGroundVehicle() else {fatalError("Actual native Rapier world unavailable")}
var old=try JSONSerialization.jsonObject(with:metadata) as! [String:Any]
old.removeValue(forKey:"materialClasses");old.removeValue(forKey:"materialClassesSource")
ground.loadDefinitions(try JSONSerialization.data(withJSONObject:old))
precondition(!ground.cellConfiguration("c136").ready,"Historical missing-material failure no longer reproduced")
var refused=false
do {_ = try NativeGroundVehicle.prepareCell(data,configuration:ground.cellConfiguration("c136"))}
catch NativeGroundVehicle.CellPreparationError.configuration {refused=true}
precondition(refused,"Unconfigured physical cell was silently accepted")
ground.loadDefinitions(metadata)
let configuration=ground.cellConfiguration("c136")
precondition(configuration.ready,"Corrected material classes not installed")
let prepared=try NativeGroundVehicle.prepareCell(data,configuration:configuration)
precondition(ground.installCell("c136",data:data,prepared:prepared),"Actual authored cell rejected by native physics")
precondition(ground.isCellLoaded("c136"),"Physical-cell readiness still false")
precondition(ground.world.step(),"Actual native physics step failed")
guard let hit=ground.world.raycast(origin:SIMD3<Float>(7,8,-20),direction:SIMD3<Float>(0,-1,0),distance:12) else {
    fatalError("Native physics has no real Barvikha spawn floor")
}
let floor=Double(8-hit.distance)
precondition(abs(floor-3.6031642)<0.025,"Native spawn floor disagrees with authored collision: \(floor)")
let result:[String:Any]=["status":"PASS","oldMissingMaterialClassesRejected":true,"materialConfigurationReady":true,
    "actualCellInstalled":ground.isCellLoaded("c136"),"nativeSpawnFloor":floor,
    "scope":"Actual native GroundVehicle preparation, Rapier cell installation and raycast using authored c136; no UIKit or physical iPhone test"]
try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
print("PASS actual Barvikha physical cell admission; native spawn floor",floor)
}
try runBarvikhaPhysicalCellCheck()
