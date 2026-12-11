import XCTest
@testable import BarvikhaEmbedded

final class LegacyTextureAdapterTests: XCTestCase {
    func testCRCMatchesStandardVector() {
        XCTAssertEqual(LegacyTextureAdapter.crc32(Data("123456789".utf8)), 0xcbf43926)
    }
    func testUnknownEncodedDescriptorIsRejected() {
        XCTAssertThrowsError(try LegacyTextureAdapter.descriptor(Data([0, 1, 2, 3]), database: "samp"))
    }
    func testContainerPreservesRealPayloadAndSource() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("texdb/example")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let text = Data("cat=0 name=Default\n\"road\" width=4 height=4\n\"copy\" \"affiliate=road\"\n".utf8)
        let data = Data([0x34,0x12,0xf0,0x83,4,0,4,0,12,0,0,0,0,0,0,0,1,2,3,4,5,6,7,8])
        let toc = Data([24,0,0,0,0,0,0,0,255,255,255,255])
        let thumbs = Data("real-thumbnail-fixture".utf8)
        for (name, bytes) in [("txt",text),("dxt.dat",data),("dxt.toc",toc),("dxt.tmb",thumbs)] {
            try bytes.write(to: folder.appendingPathComponent("example."+name))
        }
        let output = root.appendingPathComponent("converted/game.bin")
        let report = try LegacyTextureAdapter.wrap(root: root, destination: output, database: "example", variant: "dxt")
        let result = try Data(contentsOf: output)
        XCTAssertEqual(result.prefix(4), Data("RSC1".utf8))
        XCTAssertEqual(result.dropFirst(64), text + toc + data + thumbs)
        XCTAssertEqual(report["textures"] as? Int, 2)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("example.dxt.dat")), data)
        XCTAssertThrowsError(try LegacyTextureAdapter.wrap(root: root, destination: output, database: "example", variant: "dxt"))
        XCTAssertEqual(try Data(contentsOf: output), result)
    }
}
