import Foundation

// Runs the same converter used by the iPhone app on all real cache files,
// then requires byte-for-byte SHA-256 agreement with the Python reference.
@main struct VerifySwiftTextures {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let output = root.appendingPathComponent("swift-conversion")
        try LegacyTextureAdapter.prepare(root: root, destinationRoot: output)
        let old = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("texture-conversion-report.json"))) as! [String: Any]
        let new = try JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("texture-conversion-report.json"))) as! [String: Any]
        let expected = old["containers"] as! [[String: Any]], actual = new["containers"] as! [[String: Any]]
        guard expected.count == 7, actual.count == 7 else { fatalError("Incomplete conversion") }
        for (a,b) in zip(expected, actual) {
            guard a["sha256"] as? String == b["sha256"] as? String else { fatalError("Python/Swift texture payload mismatch") }
        }
        print("Seven real texture containers match the independent Python output")
        try FileManager.default.removeItem(at: output)
    }
}
