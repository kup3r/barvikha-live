import Foundation

let fm = FileManager.default
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let fixture = try JSONSerialization.jsonObject(with: data) as! [String: Any]
let references = fixture["references"] as! [[String: String]]
let parent = URL(fileURLWithPath: "/tmp/barvikha-path-test-"+UUID().uuidString, isDirectory: true)
defer { try? fm.removeItem(at: parent) }
let root = parent.appendingPathComponent("Documents")
try fm.createDirectory(at: root, withIntermediateDirectories: true)
for item in references {
    let file = root.appendingPathComponent(item["actual"]!)
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("Path regression fixture; not a game asset".utf8).write(to: file)
}
let alias = parent.appendingPathComponent("Псевдоним с другим именем")
try fm.createSymbolicLink(at: alias, withDestinationURL: root.resolvingSymlinksInPath())
let variants = [root,root.resolvingSymlinksInPath(),alias,URL(fileURLWithPath:alias.path+"/",isDirectory:true),root.appendingPathComponent(".")]
for (index, variant) in variants.enumerated() {
    let files = try ResourcePathIndex.files(in: variant)
    let lookup = Dictionary(uniqueKeysWithValues: files.map { ($0.lowercased(), $0) })
    for item in references {
        guard lookup[item["requested"]!.lowercased()] == item["actual"]! else { fatalError("Path lookup failed: \(item) under \(variant.path)") }
    }
    // Record how the old URL-length approach behaved under the same alias.
    var oldKeys: [String] = []
    if let iterator = fm.enumerator(at: variant, includingPropertiesForKeys: [.isRegularFileKey]) {
        for case let file as URL in iterator where (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true {
            oldKeys.append(String(file.path.dropFirst(variant.path.count+1)).lowercased())
        }
    }
    print("PASS path variant \(index+1): all \(references.count) actual map references; old DEFAULT.IDE present=\(oldKeys.contains("data/default.ide")); logical=\(variant.path); physical=\(variant.resolvingSymlinksInPath().path)")
}
