import XCTest
@testable import BarvikhaEmbedded

final class NativeProjectionTests: XCTestCase {
    private func fixture() throws -> (URL, URL, ResourceReceipt) {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = parent.appendingPathComponent("canonical-cache")
        let paths = ["texdb/gta3.img", "texdb/gta_int.img", "texdb/samp.img", "texdb/SAMPCOL.img", "texdb/player.img", "SAMP/main.scm", "SAMP/gta.dat", "data/gta.dat", "data/default.dat", "data/default.ide", "SAMP/settings.ini", "Textures/example.txd", "Text/american.gxt", "anim/anim.img", "anim/cuts.img", "data/paths/carrec.img", "data/script/script.img", "SAMP/script.img"]
        var files: [ResourceFile] = []
        for path in paths {
            let file = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Synthetic copy fixtures only; never passed to a native game API.
            var data = Data(path.utf8)
            if path == "data/default.dat" { data = Data("IDE DATA\\DEFAULT.IDE\n".utf8) }
            if path.hasSuffix(".img") {
                data = Data("VER2".utf8) + Data(repeating: 0, count: path == "texdb/gta3.img" ? 2_097_148 : 4)
            }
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
    func testWorldPathsResolveActualCaseAndMissingReferenceFails() throws {
        let (parent, source, receipt) = try fixture()
        defer { try? FileManager.default.removeItem(at: parent) }
        let config = source.appendingPathComponent("SAMP/gta.dat")
        try Data("# Keep comments\nIMG MODELS\\CLOTHES.IMG\nIPL SAMP\\settings.ini\n".utf8).write(to: config)
        let root = try NativeProjection.prepare(receipt, source: source, work: parent.appendingPathComponent("work"))
        let actual = try String(contentsOf: root.appendingPathComponent("data/gta.dat"), encoding: .utf8)
        XCTAssertEqual(actual, "# Keep comments\nIMG models/clothes.img\nIPL SAMP/settings.ini\n")
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("models/clothes.img")), try Data(contentsOf: source.appendingPathComponent("texdb/player.img")))
        try Data("IPL DATA\\MAPS\\missing.ipl\n".utf8).write(to: config)
        XCTAssertThrowsError(try NativeProjection.prepare(receipt, source: source, work: parent.appendingPathComponent("other-work"))) { error in
            XCTAssertTrue(error.localizedDescription.contains("DATA/MAPS/missing.ipl"))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: parent.appendingPathComponent("other-work/last-world-error.json").path))
    }
    func testDefaultIDEIsResolvedThroughRootSymlinkAndDirectoryURL() throws {
        let (parent, source, receipt) = try fixture()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = try NativeProjection.prepare(receipt, source: source, work: parent.appendingPathComponent("work"))
        let alias = parent.appendingPathComponent("Длинный псевдоним Documents")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root.resolvingSymlinksInPath())
        let directoryURL = URL(fileURLWithPath: alias.path + "/", isDirectory: true)
        try Data("IDE DATA\\DEFAULT.IDE\n".utf8).write(to: root.appendingPathComponent("data/default.dat"))
        XCTAssertTrue(try ResourcePathIndex.files(in: directoryURL).contains("data/default.ide"))
        try WorldProjection.apply(root: directoryURL)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("data/default.dat"), encoding: .utf8), "IDE data/default.ide\n")
        XCTAssertEqual(try String(contentsOf: source.appendingPathComponent("data/default.dat"), encoding: .utf8), "IDE DATA\\DEFAULT.IDE\n")
    }
    func testSecondPreparationReusesCompleteFilesAndRebuildsAnIncompleteCopy() throws {
        let (parent, source, original) = try fixture()
        defer { try? FileManager.default.removeItem(at: parent) }
        var files = original.files
        let text = Data("cat=0 name=Default\n\"road\" width=4 height=4\n".utf8)
        let payload = Data([0x34,0x12,0xf0,0x83,4,0,4,0,12,0,0,0,0,0,0,0,1,2,3,4,5,6,7,8])
        let toc = Data([24,0,0,0,0,0,0,0])
        for database in ["gta3","gta_int","samp","menu","mobile","player","txd"] {
            let variant = database == "player" ? "pvr" : "dxt"
            for (suffix, bytes) in [("txt",text),(variant+".dat",payload),(variant+".toc",toc),(variant+".tmb",Data("thumbnail".utf8))] {
                let path = "texdb/\(database)/\(database).\(suffix)"
                let file = source.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: file)
                files.append(ResourceFile(path: path, bytes: Int64(bytes.count), sha256: try LauncherValidation.sha256(of: file)))
            }
        }
        let receipt = ResourceReceipt(directory: original.directory, archiveSHA256: original.archiveSHA256, platform: original.platform, complete: true, files: files)
        let work = parent.appendingPathComponent("work")
        let first = try PreparedGameFiles.prepare(receipt, source: source, work: work) { _,_ in }
        let marker = first.appendingPathComponent("native-settings-marker")
        try Data("keep runtime settings".utf8).write(to: marker)
        let second = try PreparedGameFiles.prepare(receipt, source: source, work: work) { _,_ in }
        XCTAssertEqual(first.path, second.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        try FileManager.default.removeItem(at: second.appendingPathComponent("textures/game.bin"))
        let third = try PreparedGameFiles.prepare(receipt, source: source, work: work) { _,_ in }
        XCTAssertNotEqual(second.path, third.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: third.appendingPathComponent("textures/game.bin").path))
        for file in files { XCTAssertEqual(try LauncherValidation.sha256(of: source.appendingPathComponent(file.path)), file.sha256) }
    }
}
