import XCTest
import UIKit
import Darwin
@testable import BarvikhaEmbedded

@MainActor final class NativeHUDOverlayTests: XCTestCase {
    private func snapshot(modal: Bool = false) -> [String: Any] {
        ["width":1280,"height":591,"touchWidth":3840,"touchHeight":1773,"modal":modal,
         "regions":[["x":100,"y":100,"w":100,"h":100]],
         "images":[["name":"radar_atlas","x":20,"y":20,"w":174,"h":174,"u":0.4,"v":0.4,"u2":0.6,"v2":0.6,"radius":12,"radar":true,"playerU":0.5,"playerV":0.5,"heading":90],
                   ["name":"hud1_icon_health","x":220,"y":30,"w":30,"h":30]]]
    }
    func testUIKitDecodesAndDrawsRadarAndOriginalIcon() throws {
        let view = BarvikhaHUDOverlayView(frame: CGRect(x:0,y:0,width:1280,height:591))
        XCTAssertTrue(view.apply(snapshot:snapshot()))
        let image = UIGraphicsImageRenderer(size: view.bounds.size).image { _ in view.draw(view.bounds) }
        XCTAssertNotNil(image.cgImage)
        XCTAssertEqual(view.spriteCount,2)
        XCTAssertEqual(view.loadedImageCount,2)
        XCTAssertTrue(view.missingImageNames.isEmpty)
        // A non-transparent image layer must actually be produced, including
        // bitmap pixels; the old mimgui mock could only verify draw commands.
        let cg = try XCTUnwrap(image.cgImage)
        let bytes = try XCTUnwrap(cg.dataProvider?.data) as Data
        XCTAssertTrue(bytes.contains { $0 != 0 })
    }
    func testActualLuaHUDSnapshotDrawsEveryReferencedImage() throws {
        let url=try XCTUnwrap(Bundle(for:NativeHUDOverlayTests.self).url(forResource:"native-hud-snapshot",withExtension:"json"))
        let data=try Data(contentsOf:url)
        let snapshot=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let view=BarvikhaHUDOverlayView(frame:CGRect(x:0,y:0,width:1280,height:591))
        XCTAssertTrue(view.apply(snapshot:snapshot))
        _=UIGraphicsImageRenderer(size:view.bounds.size).image {_ in view.draw(view.bounds)}
        XCTAssertGreaterThanOrEqual(view.loadedImageCount,10)
        XCTAssertTrue(view.missingImageNames.isEmpty)
        XCTAssertTrue(view.captures(point:CGPoint(x:130,y:100))) // minimap opens map
        XCTAssertFalse(view.captures(point:CGPoint(x:700,y:400))) // camera area
    }
    func testCapturedFingerMovesOutsideButtonWithoutEnteringCameraRoute() {
        let view=BarvikhaHUDOverlayView(frame:CGRect(x:0,y:0,width:640,height:295.5))
        XCTAssertTrue(view.apply(snapshot:snapshot()))
        XCTAssertNotNil(view.hitTest(CGPoint(x:75,y:75),with:nil))
        XCTAssertNil(view.hitTest(CGPoint(x:300,y:200),with:nil))
        var events:[(Int32,Int32,Int32,Int32)] = []
        view.touchSink={ events.append(($0,$1,$2,$3)) }
        view.routeTouch(type:2,identifier:32,point:CGPoint(x:75,y:75))
        view.routeTouch(type:3,identifier:32,point:CGPoint(x:300,y:200))
        view.routeTouch(type:1,identifier:32,point:CGPoint(x:300,y:200))
        XCTAssertEqual(events.map{$0.0},[2,3,1])
        XCTAssertEqual(events.map{$0.1},[32,32,32])
        XCTAssertEqual(events[0].2,450)
        XCTAssertEqual(events[1].2,1800)
        XCTAssertEqual(events[1].3,1200)
    }
    func testMapModalCapturesBackgroundAndMalformedSnapshotsAreRejected() {
        let view=BarvikhaHUDOverlayView(frame:CGRect(x:0,y:0,width:1280,height:591))
        XCTAssertTrue(view.apply(snapshot:snapshot(modal:true)))
        XCTAssertTrue(view.captures(point:CGPoint(x:900,y:400)))
        var bad=snapshot();bad["width"]=Double.nan
        XCTAssertFalse(view.apply(snapshot:bad))
        bad=snapshot();bad["images"]=[["name":"../escape","x":0,"y":0,"w":10,"h":10]]
        XCTAssertFalse(view.apply(snapshot:bad))
    }
    func testOwnLuaBridgeSymbolIsVisibleToFFI() {
        XCTAssertNotNil(dlsym(UnsafeMutableRawPointer(bitPattern:-2),"BarvikhaHUDSubmit"))
    }
    func testOnlinePreparationRestoresBaseTablesWithoutChangingCanonicalCache() throws {
        let fm=FileManager.default
        let folder=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:folder)}
        let root=folder.appendingPathComponent("work"),baseline=folder.appendingPathComponent("canonical")
        for parent in [root,baseline] {try fm.createDirectory(at:parent.appendingPathComponent("data"),withIntermediateDirectories:true)}
        let peds=Data("peds\n7, normal, normal\nend\n".utf8),cars=Data("cars\n411, infernus, infernus\nend\n".utf8)
        try peds.write(to:baseline.appendingPathComponent("data/peds.ide"));try cars.write(to:baseline.appendingPathComponent("data/vehicles.ide"))
        try Data("8, offline_skin".utf8).write(to:root.appendingPathComponent("data/peds.ide"))
        try Data("411, bugattidivo".utf8).write(to:root.appendingPathComponent("data/vehicles.ide"))
        try OfflineTestContent.restoreOnlineDefinitions(root:root,baseline:baseline)
        for (name,data) in [("peds.ide",peds),("vehicles.ide",cars)] {
            XCTAssertEqual(try Data(contentsOf:root.appendingPathComponent("data/\(name)")),data)
            XCTAssertEqual(try Data(contentsOf:baseline.appendingPathComponent("data/\(name)")),data)
        }
    }
}
