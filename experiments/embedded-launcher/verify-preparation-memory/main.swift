import Foundation
import CryptoKit
import Darwin

let args = CommandLine.arguments
let cache = URL(fileURLWithPath: args[1], isDirectory: true)
let output = URL(fileURLWithPath: args[2], isDirectory: true)
let models = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [String: Any]
let textures = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[4]))) as! [String: Any]
let resultURL = URL(fileURLWithPath: args[5])
let label = args[6]
let fm = FileManager.default
guard !fm.fileExists(atPath: output.path) else { fatalError("Use a new isolated output") }
try fm.createDirectory(at: output, withIntermediateDirectories: true)
var samples: [[String: Any]] = []
func peak() -> UInt64 {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
    return UInt64(usage.ru_maxrss) // Darwin reports bytes.
}
func sample(_ phase: String) {
    let bytes = peak()
    samples.append(["phase":phase,"peakResidentBytes":bytes])
    let partial: [String:Any] = ["label":label,"peakResidentBytes":bytes,"samples":samples,"complete":false]
    if let data = try? JSONSerialization.data(withJSONObject: partial, options: [.prettyPrinted,.sortedKeys]) { try? data.write(to: resultURL, options: .atomic) }
    print("\(label): \(phase), peak RSS \(bytes)")
    fflush(stdout)
}
func sha256(_ location: URL) throws -> String {
    let file = try FileHandle(forReadingFrom: location)
    defer { try? file.close() }
    var hash = SHA256()
    while try autoreleasepool(invoking: {
        guard let bytes = try file.read(upToCount: 1_048_576), !bytes.isEmpty else { return false }
        hash.update(data: bytes)
        return true
    }) {}
    return hash.finalize().map { String(format:"%02x",$0) }.joined()
}
for path in LegacyModelAdapter.paths {
    let source = cache.appendingPathComponent(path), destination = output.appendingPathComponent(path)
    try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    let copied = source.path.withCString { input in destination.path.withCString { target in clonefile(input,target,0) } }
    if copied != 0 { try fm.copyItem(at: source, to: destination) }
}
sample("begin")
// One long-lived pool reproduces the lifetime of a preparation task. The fixed
// production converters must release their temporary objects inside this pool.
try autoreleasepool {
    try LegacyModelAdapter.prepare(root: output)
    sample("models-complete")
    var last = -1
    try LegacyTextureAdapter.prepare(root: cache, destinationRoot: output) { value, _ in
        let percent = Int(value * 100)
        if percent / 10 > last { last = percent / 10; sample("textures-\(percent)%") }
    }
    sample("textures-complete")
    let expectedModels = models["archives"] as! [[String: Any]]
    for path in LegacyModelAdapter.paths {
        let expected = expectedModels.first { $0["path"] as? String == path }!
        guard try sha256(output.appendingPathComponent(path)) == expected["sha256"] as? String else { fatalError("Model output changed: \(path)") }
    }
    let actual = try JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("texture-conversion-report.json"))) as! [String: Any]
    let expectedTextures = textures["containers"] as! [[String: Any]]
    let actualTextures = actual["containers"] as! [[String: Any]]
    guard actualTextures.count == 7 else { fatalError("Incomplete texture conversion") }
    for item in actualTextures {
        let expected = expectedTextures.first { $0["database"] as? String == item["database"] as? String }!
        guard item["sha256"] as? String == expected["sha256"] as? String else { fatalError("Texture output changed") }
    }
}
sample("verified-12-outputs")
let result: [String: Any] = ["label":label,"complete":true,"peakResidentBytes":peak(),"samples":samples,"modelSHA256Matches":5,"textureSHA256Matches":7,"physicalCrashCauseConfirmed":false]
try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys]).write(to: resultURL, options: .atomic)
