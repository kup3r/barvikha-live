import Foundation

private final class TestGraphicsStore: NativeAppSettingsStorage {
    private var values: [String: Any] = [:]
    func object(forKey defaultName: String) -> Any? { values[defaultName] }
    func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
}

@main struct CheckGraphicsOptions {
    static func main() throws {
        typealias Snapshot = NativeAppSettings.Snapshot
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label); checks += 1
        }
        let old = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"frameRate":90,"renderScale":0.75}"#.utf8))
        check(!old.gpsDistanceVisible && !Snapshot().gpsDistanceVisible,"existing and new installs opt out of GPS distance")
        check(old.groundShadows && old.renderScale == 0.75, "legacy stores keep visuals and scale")
        let invalid = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"groundShadows":"bad","renderScale":0.9}"#.utf8))
        check(invalid.groundShadows && invalid.renderScale == 0.9, "wrong shadow type does not erase unrelated values")
        check(Snapshot.graphicsCaps(maximum:60,saved:90)==[30,60], "60 Hz cannot choose 90 or 120")
        check(Snapshot.graphicsCaps(maximum:120,saved:60)==[30,60,120], "ProMotion offers its actual maximum")
        check(Snapshot.graphicsCaps(maximum:120,saved:90)==[30,60,90,120], "supported previous limit remains visible")
        check(Snapshot.graphicsCaps(maximum:24,saved:120)==[24], "sub-30 display remains valid")
        var snapshot = NativeAppSettings.defaults
        snapshot.radarVisible = false; snapshot.masterVolume = 0.4
        snapshot.applyGraphicsPreset(0)
        check(snapshot.renderScale == 0.65 && snapshot.frameRate == 30 && !snapshot.groundShadows, "light preset controls actual three values")
        check(!snapshot.radarVisible && snapshot.masterVolume == 0.4, "presets do not reset unrelated settings")
        check(snapshot.drawableSize(bounds: CGSize(width:400,height:200),displayScale:2)==CGSize(width:520,height:260), "65% preset changes actual drawable dimensions")
        check(snapshot.effectiveFrameRate(maximum:60)==30, "light preset delivers 30 request")
        snapshot.applyGraphicsPreset(1)
        check(snapshot.renderScale == 0.85 && snapshot.frameRate == 60 && snapshot.groundShadows, "balanced preset")
        snapshot.applyGraphicsPreset(2)
        check(snapshot.renderScale == 1 && snapshot.frameRate == 60 && snapshot.groundShadows, "sharp preset")
        let beforeInvalid = snapshot
        snapshot.applyGraphicsPreset(7)
        check(snapshot == beforeInvalid, "invalid preset is a no-op")
        let storage = TestGraphicsStore()
        let store = NativeAppSettings(storage: storage)
        store.update { $0.gpsDistanceVisible=true; $0.applyGraphicsPreset(0) }
        let reopened = NativeAppSettings(storage: storage)
        check(!reopened.snapshot.groundShadows && reopened.snapshot.renderScale == 0.65, "real store roundtrip preserves opt-out")
        check(reopened.snapshot.gpsDistanceVisible,"GPS toggle survives presets and restart")
        reopened.reset()
        check(!NativeAppSettings(storage:storage).snapshot.gpsDistanceVisible,"reset opts out of distance")
        check(NativeAppSettings(storage: storage).snapshot.groundShadows, "reset restores original shadows")
        print("Graphics settings checks: \(checks)")
    }
}
