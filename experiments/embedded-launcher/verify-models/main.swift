import Foundation
import CryptoKit

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let expected = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))) as! [String: Any]
let archives = expected["archives"] as! [[String: Any]]
func sha256(_ file: URL) throws -> String {
    let stream = try FileHandle(forReadingFrom: file)
    defer { try? stream.close() }
    var digest = SHA256()
    while let bytes = try stream.read(upToCount: 1_048_576), !bytes.isEmpty { digest.update(data: bytes) }
    return digest.finalize().map { String(format: "%02x", $0) }.joined()
}
for path in LegacyModelAdapter.paths {
    let file = root.appendingPathComponent(path)
    let report = try LegacyModelAdapter.adapt(file)
    let reference = archives.first { $0["path"] as? String == path }!
    let actual = try sha256(file)
    guard actual == reference["sha256"] as? String else { fatalError("Python/Swift geometry mismatch: \(path) \(actual)") }
    let before = actual
    _ = try LegacyModelAdapter.adapt(file)
    guard try sha256(file) == before else { fatalError("Second model adaptation modified a prepared archive") }
    print("PASS real archive, Python/Swift SHA256 and second preparation: \(path) \(report["converted"]!) \(actual)")
}
