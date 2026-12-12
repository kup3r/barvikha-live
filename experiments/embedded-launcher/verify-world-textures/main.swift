import Foundation
import CryptoKit
import Darwin

enum ResourceError: Error { case unsafePath }
enum GameResourceInstaller {
    static func safeURL(root: URL, path: String) throws -> URL {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { throw ResourceError.unsafePath }
        return root.appendingPathComponent(path)
    }
}
let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let plan = try Data(contentsOf: URL(fileURLWithPath: args[2]))
let golden = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [String: Any]
let hashes = golden["dictionaries"] as! [String: [String: Any]]
let decoded = try JSONDecoder().decode(WorldTextureDictionaries.Plan.self, from: plan)
try WorldTextureDictionaries.prepare(root: root, planData: plan) { value, label in print(label) }
var verified = 0
for name in hashes.keys.sorted() {
    let url = root.appendingPathComponent(decoded.version == 2 ? "mods/modpack/texdb/\(name).bin" : "textures/\(name).bin")
    let file = try FileHandle(forReadingFrom: url)
    var digest = SHA256()
    while try autoreleasepool(invoking: {
        guard let data = try file.read(upToCount: 1_048_576), !data.isEmpty else { return false }
        digest.update(data: data); return true
    }) {}
    try file.close()
    let sha = digest.finalize().map { String(format: "%02x", $0) }.joined()
    guard sha == hashes[name]!["sha256"] as! String else { fatalError("Dictionary mismatch: \(name)") }
    verified += 1
}
try WorldTextureDictionaries.prepare(root: root, planData: plan) { _, message in print(message) }
var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
let result: [String: Any] = ["dictionariesSHA256Matched":verified,"peakResidentBytes":UInt64(usage.ru_maxrss),"idempotenceChecked":true,"physicalTexturesConfirmed":false]
try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys]).write(to: URL(fileURLWithPath: args[4]))
guard verified == hashes.count, usage.ru_maxrss < 256*1024*1024 else { fatalError("Memory/count regression") }
print("PASS \(verified) dictionary SHA256 checks; peak RSS \(usage.ru_maxrss) bytes")
