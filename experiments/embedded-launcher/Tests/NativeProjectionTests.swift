import XCTest
@testable import BarvikhaEmbedded

final class NativeProjectionTests: XCTestCase {
    private func fixture() throws -> (URL, URL, ResourceReceipt) {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = parent.appendingPathComponent("canonical-cache")
        let paths = ["texdb/gta3.img", "texdb/gta_int.img", "texdb/samp.img", "texdb/SAMPCOL.img", "texdb/player.img", "SAMP/main.scm", "SAMP/gta.dat", "data/gta.dat", "SAMP/settings.ini", "Textures/example.txd"]
        var files: [ResourceFile] = []
        for path in paths {
            let file = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Synthetic copy fixtures only; never passed to a native game API.
            let data = path == "texdb/gta3.img" ? Data(repeating: 0x31, count: 2_097_152) : Data(path.utf8)
            try data.write(to: file)
            files.append(ResourceFile(path: path, bytes: Int64(data.count), sha256: try LauncherValidation.sha256(of: file)))
        }
        return (parent, source, ResourceReceipt(directory: "cache-"+UUID().uuidString, archiveSHA256: "fixture", platform: "android-assets", complete: true, files: files))
    }
    func testProjectionEditsCannotChangeCanonicalFiles() throws {
        let (parent, source, receipt) = try fixture()
        defer { try? FileManager.default.removeItem(at: parent) }
        let projected = try NativeProjection.prepare(receipt, source: source, work: parent.appendingPathComponent("work"))
        XCTAssertEqual(projected.lastPathComponent, "Documents")
        XCTAssertEqual(try Data(contentsOf: projected.appendingPathComponent("data/gta.dat")), Data("SAMP/gta.dat".utf8))
        XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("data/gta.dat")), Data("data/gta.dat".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: projected.appendingPathComponent("textures/example.txd").path))
        let output = projected.appendingPathComponent("texdb/gta3.img")
        let writer = try FileHandle(forWritingTo: output)
        try writer.write(contentsOf: Data([0xFF])); try writer.close()
        try Data("changed settings".utf8).write(to: projected.appendingPathComponent("SAMP/settings.ini"))
        for file in receipt.files {
            XCTAssertEqual(try LauncherValidation.sha256(of: source.appendingPathComponent(file.path)), file.sha256, file.path)
        }
        XCTAssertNotEqual(try LauncherValidation.sha256(of: output), receipt.files.first { $0.path == "texdb/gta3.img" }!.sha256)
    }
    func testFailedProjectionRemovesOnlyItsWorkingFiles() throws {
        let (parent, source, receipt) = try fixture()
        defer { try? FileManager.default.removeItem(at: parent) }
        let work = parent.appendingPathComponent("work")
        try FileManager.default.removeItem(at: source.appendingPathComponent("texdb/SAMPCOL.img"))
        XCTAssertThrowsError(try NativeProjection.prepare(receipt, source: source, work: work))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).isEmpty)
        let original = receipt.files.first { $0.path == "texdb/gta3.img" }!
        XCTAssertEqual(try LauncherValidation.sha256(of: source.appendingPathComponent(original.path)), original.sha256)
    }
}
