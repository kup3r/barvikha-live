import XCTest
import CryptoKit
@testable import BarvikhaEmbedded

final class WorldTextureDictionaryTests: XCTestCase {
    func testGlobalBankUsesModpackOverrideAndKeepsBaseBankAndPixels() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent("textures"), withIntermediateDirectories: true)
        let base = Data("original prepared game bank".utf8)
        try base.write(to: root.appendingPathComponent("textures/game.bin"))
        let recordBytes = Data([0x52,0xa1,0xf0,0x83,4,0,4,0,12,0,0,0,0,0,0,0,1,2,3,4,5,6,7,8])
        try recordBytes.write(to: root.appendingPathComponent("source.dat"))
        let record = WorldTextureDictionaries.Record(source: "source.dat", offset: 0, bytes: 24, header: recordBytes.prefix(16).map { String(format: "%02x", $0) }.joined(), name: "bs_gen01")
        let plan = try JSONEncoder().encode(WorldTextureDictionaries.Plan(version: 2, dictionaries: ["game":[record]], missing: [:]))
        try WorldTextureDictionaries.prepare(root: root, planData: plan)
        let output = root.appendingPathComponent("mods/modpack/texdb/game.bin")
        let data = try Data(contentsOf: output)
        XCTAssertEqual(data.prefix(4), Data("RSC1".utf8))
        XCTAssertEqual(data.suffix(22), recordBytes.suffix(22))
        XCTAssertEqual(data.suffix(24).prefix(2), Data([0xb7,0xb4])) // lower-case name hash
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("textures/game.bin")), base)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("source.dat")), recordBytes)
        let modified = try output.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try WorldTextureDictionaries.prepare(root: root, planData: plan)
        XCTAssertEqual(try output.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, modified)
    }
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
    func testActualCacheAddsMissingPed8AndPreservesOtherDefinitions() throws {
        let bundle = Bundle(for: WorldTextureDictionaryTests.self)
        let fixtureURL = try XCTUnwrap(bundle.url(forResource: "offline-models", withExtension: "json"))
        let fixture = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: fixtureURL))
        let originalPeds = try XCTUnwrap(fixture["originalPeds"])
        let originalVehicles = try XCTUnwrap(fixture["originalVehicles"])
        XCTAssertEqual(SHA256.hash(data: Data(originalPeds.utf8)).map { String(format: "%02x", $0) }.joined(), fixture["sourcePedsSHA256"])
        XCTAssertEqual(SHA256.hash(data: Data(originalVehicles.utf8)).map { String(format: "%02x", $0) }.joined(), fixture["sourceVehiclesSHA256"])
        let skin = try XCTUnwrap(fixture["skinDefinition"])
        // Reproduce the exact 0.10.0 failure on the actual base table.
        XCTAssertThrowsError(try OfflineTestContent.replaceDefinition(in: originalPeds, id: 8, replacement: skin))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        for directory in ["data", "SAMP"] { try fm.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true) }
        try originalPeds.write(to: root.appendingPathComponent("data/peds.ide"), atomically: true, encoding: .utf8)
        try originalVehicles.write(to: root.appendingPathComponent("data/vehicles.ide"), atomically: true, encoding: .utf8)
        try "peds\n\(skin)\nend\n".write(to: root.appendingPathComponent("SAMP/peds.ide"), atomically: true, encoding: .utf8)
        try "cars\n\(fixture["divoDefinition"]!)\nend\n".write(to: root.appendingPathComponent("SAMP/vehicles.ide"), atomically: true, encoding: .utf8)
        try OfflineTestContent.installModelDefinitions(root: root)
        let installed = try String(contentsOf: root.appendingPathComponent("data/peds.ide"), encoding: .utf8)
        XCTAssertEqual(installed.components(separatedBy: .newlines).filter { $0.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) == "8" }, [skin])
        let originalLines = originalPeds.components(separatedBy: .newlines)
        let withoutSkin = installed.components(separatedBy: .newlines).filter { $0 != skin }
        XCTAssertEqual(withoutSkin, originalLines)
        let vehicles = try String(contentsOf: root.appendingPathComponent("data/vehicles.ide"), encoding: .utf8)
        XCTAssertTrue(vehicles.contains("411,   bugattidivo"))
        try OfflineTestContent.installModelDefinitions(root: root)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("data/peds.ide"), encoding: .utf8), installed)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("data/vehicles.ide"), encoding: .utf8), vehicles)
    }
    func testPedSectionRejectsAmbiguousOrUnterminatedTables() throws {
        let skin = "8, 1chel_v_kepke, BMOTR1, CIVMALE"
        for table in ["cars\n7, other, other\nend\n", "peds\n7, other, other\n", "peds\n8, old, old\n008, duplicate, duplicate\nend\n", "peds\nend\npeds\nend\n"] {
            XCTAssertThrowsError(try OfflineTestContent.installPedDefinition(in: table, id: 8, replacement: skin))
        }
        let table = "# 8, comment, ignored\ncars\n8, vehicle, vehicle\nend\n PEDS \n7, male01, male01\nEND\n"
        let installed = try OfflineTestContent.installPedDefinition(in: table, id: 8, replacement: skin)
        XCTAssertTrue(installed.contains("7, male01, male01\n\(skin)\nEND"))
        XCTAssertTrue(installed.contains("cars\n8, vehicle, vehicle\nend"))
        XCTAssertThrowsError(try OfflineTestContent.installPedDefinition(in: table, id: 8, replacement: "9, wrong, wrong"))
    }
}
