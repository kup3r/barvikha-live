import XCTest
@testable import BarvikhaEmbedded

final class LegacyModelAdapterTests: XCTestCase {
    private func words(_ values: [UInt32]) -> Data {
        values.reduce(into: Data()) { data, value in
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
    }
    func testRejectsTruncatedAndOutOfBoundsEnvelopes() throws {
        XCTAssertThrowsError(try LegacyModelAdapter.decode(words([0xac134af0])))
        XCTAssertThrowsError(try LegacyModelAdapter.decode(words([0xac134af0,4096,2,0])))
        XCTAssertNil(try LegacyModelAdapter.decode(Data("ordinary model".utf8)))
    }
    func testWrapperRemovalPreservesArchiveIndexAndOtherSectorsAndIsIdempotent() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".img")
        defer { try? FileManager.default.removeItem(at: url) }
        var archive = Data("VER2".utf8) + words([1,1])
        archive.append(contentsOf: [1,0,0,0]) // streaming size 1 sector, archive size 0
        archive.append(Data("example.dff".utf8)); archive.append(Data(repeating: 0, count: 24-11))
        archive.append(Data(repeating: 0xab, count: 2048-archive.count))
        // Short source files have zero complete encrypted sectors in this codec.
        let payload = words([16,12,0x1803ffff,1,0,0x1803ffff])
        archive.append(words([0xac134af0,UInt32(payload.count),0,0])); archive.append(payload)
        archive.append(Data(repeating: 0, count: 4096-archive.count))
        try archive.write(to: url)
        _ = try LegacyModelAdapter.adapt(url)
        let actual = try Data(contentsOf: url)
        XCTAssertEqual(actual.prefix(2048), archive.prefix(2048))
        XCTAssertEqual(actual[2048..<(2048+payload.count)], payload)
        XCTAssertEqual(actual.count, 4096)
        _ = try LegacyModelAdapter.adapt(url)
        XCTAssertEqual(try Data(contentsOf: url), actual)
    }
    func testRejectsArchiveEntryOutsideFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".img")
        defer { try? FileManager.default.removeItem(at: url) }
        var data = Data("VER2".utf8) + words([1,0xffffffff,1])
        data.append(Data(repeating: 0, count: 2048-data.count))
        try data.write(to: url)
        XCTAssertThrowsError(try LegacyModelAdapter.adapt(url))
    }
}
