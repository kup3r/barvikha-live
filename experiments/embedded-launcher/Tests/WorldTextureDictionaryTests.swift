import XCTest
@testable import BarvikhaEmbedded

final class WorldTextureDictionaryTests: XCTestCase {
    func testNamedDictionaryPreservesPixelBytesAndReusesReceipt() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("texdb/example.dxt.dat")
        try fm.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data([0x34,0x12,0xf0,0x83,4,0,4,0,12,0,0,0,0,0,0,0,1,2,3,4,5,6,7,8])
        try original.write(to: source)
        let record = WorldTextureDictionaries.Record(source: "texdb/example.dxt.dat", offset: 0, bytes: 24, header: original.prefix(16).map { String(format: "%02x", $0) }.joined(), name: "road", attributes: "alphamode=2 camnorm=1 format=4 stream=0")
        let plan = WorldTextureDictionaries.Plan(version: 1, dictionaries: ["lisyfox":[record]], missing: [:])
        let planData = try JSONEncoder().encode(plan)
        try WorldTextureDictionaries.prepare(root: root, planData: planData)
        let output = root.appendingPathComponent("textures/lisyfox.bin")
        let data = try Data(contentsOf: output)
        XCTAssertEqual(data.prefix(4), Data("RSC1".utf8))
        XCTAssertNotNil(data.range(of: Data("alphamode=2 camnorm=1 format=4 stream=0".utf8)))
        let offset = data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 48, as: UInt32.self)) }
        XCTAssertEqual(data.suffix(from: Int(offset)+2), original.dropFirst(2))
        XCTAssertEqual(try Data(contentsOf: source), original)
        let modified = try output.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try WorldTextureDictionaries.prepare(root: root, planData: planData)
        XCTAssertEqual(try output.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, modified)
        try fm.removeItem(at: output)
        try WorldTextureDictionaries.prepare(root: root, planData: planData)
        XCTAssertEqual(try Data(contentsOf: output), data)
    }
    func testWrongRecordHeaderAndReservedNamesFailWithoutTouchingSource() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let original = Data(repeating: 0, count: 24)
        try original.write(to: root.appendingPathComponent("input.dat"))
        let record = WorldTextureDictionaries.Record(source: "input.dat", offset: 0, bytes: 24, header: "bad", name: "road")
        for name in ["roads","game","../escape"] {
            let plan = WorldTextureDictionaries.Plan(version: 1, dictionaries: [name:[record]], missing: [:])
            XCTAssertThrowsError(try WorldTextureDictionaries.prepare(root: root, planData: JSONEncoder().encode(plan)))
        }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("input.dat")), original)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("textures/roads.bin").path))
    }
    func testOfflineModelDefinitionUsesRealDivoLineAndKeepsOtherRows() throws {
        let sample = "cars\n411, infernus, infernus, car\n412, voodoo, voodoo, car\nend\n"
        let divo = try OfflineTestContent.definition("cars\n15145, bugattidivo, bugattidivo, car, SUPERGT\nend\n", id: 15145, newID: 411)
        let result = try OfflineTestContent.replaceDefinition(in: sample, id: 411, replacement: divo)
        XCTAssertTrue(result.contains("411, bugattidivo, bugattidivo, car, SUPERGT"))
        XCTAssertTrue(result.contains("412, voodoo, voodoo, car"))
        XCTAssertEqual(try OfflineTestContent.replaceDefinition(in: result, id: 411, replacement: divo), result)
        XCTAssertThrowsError(try OfflineTestContent.replaceDefinition(in: "cars\nend", id: 411, replacement: divo))
    }
}
