import XCTest
import ZIPFoundation
@testable import BarvikhaLauncher

final class ResourceInstallerTests: XCTestCase {
    private func archive(_ entries: [(String, Data, Entry.EntryType)], in root: URL) throws -> URL {
        let url = root.appendingPathComponent("test.zip")
        let zip = try Archive(url: url, accessMode: .create)
        for (path, bytes, type) in entries {
            try zip.addEntry(with: path, type: type, uncompressedSize: Int64(bytes.count), compressionMethod: .deflate) { position, size in
                bytes.subdata(in: Int(position)..<min(bytes.count, Int(position)+size))
            }
        }
        return url
    }
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    func testExtractVerifyAndDetectTampering() throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let data = Data("game data".utf8)
        let zip = try archive([("models/test.bin", data, .file)], in: root)
        let name = "cache-"+UUID().uuidString
        let target = root.appendingPathComponent(name)
        let files = try GameResourceInstaller.extract(zip, to: target, maxBytes: Int64(data.count), fileCount: 1) { _ in }
        let receipt = ResourceReceipt(directory: name, archiveSHA256: "test", platform: "android-assets", complete: false, files: files)
        try GameResourceInstaller.verify(receipt, root: root) { _,_ in }
        try Data("bad data!".utf8).write(to: target.appendingPathComponent("models/test.bin"))
        XCTAssertThrowsError(try GameResourceInstaller.verify(receipt, root: root) { _,_ in })
    }
    func testRejectPathsSymlinksAndExpandedSize() throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        for path in ["../escape", "/absolute", "dir/../../escape", "C:/outside", "dir\\outside", "dir/./file"] {
            XCTAssertThrowsError(try GameResourceInstaller.safeURL(root: root, path: path))
        }
        let zip = try archive([("link", Data("../escape".utf8), .symlink)], in: root)
        let target = root.appendingPathComponent("unpacked")
        XCTAssertThrowsError(try GameResourceInstaller.extract(zip, to: target, maxBytes: 100, fileCount: 1) { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        try FileManager.default.removeItem(at: zip)
        let big = try archive([("file", Data(repeating: 0, count: 200), .file)], in: root)
        XCTAssertThrowsError(try GameResourceInstaller.extract(big, to: target, maxBytes: 10, fileCount: 1) { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }
    func testRejectCaseCollisionsAndWrongFileCount() throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let zip = try archive([("A", Data([1]), .file), ("a", Data([2]), .file)], in: root)
        let target = root.appendingPathComponent("unpacked")
        XCTAssertThrowsError(try GameResourceInstaller.extract(zip, to: target, maxBytes: 2, fileCount: 2) { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        try FileManager.default.removeItem(at: zip)
        let one = try archive([("A", Data([1]), .file)], in: root)
        XCTAssertThrowsError(try GameResourceInstaller.extract(one, to: target, maxBytes: 1, fileCount: 2) { _ in })
    }
    func testAdaptiveGeometryUsesWideScreen() {
        for width: CGFloat in [810,960,1174,1300] {
            let g = LauncherGeometry(width: width, leading: width>1100 ? 75 : 0, trailing: width>1100 ? 75 : 0)
            XCTAssertGreaterThan(g.heroWidth, 300)
            XCTAssertGreaterThanOrEqual(g.heroY-51, 50)
            XCTAssertLessThan(g.heroX+g.heroWidth, g.rightX)
            XCTAssertLessThanOrEqual(g.rightX+g.rightWidth, width)
            XCTAssertEqual(g.heroY+g.heroHeight, 470, accuracy: 0.01)
        }
        XCTAssertGreaterThan(LauncherGeometry(width: 1174, leading: 75, trailing: 75).heroWidth, 550)
    }
    func testUpdateArchiveReplacesFilesInsideNewInstallation() throws {
        let root = try root(); defer { try? FileManager.default.removeItem(at: root) }
        let zip = try archive([("keep.bin", Data([1]), .file), ("SAMP/settings.ini", Data([2,3]), .file)], in: root)
        let target = root.appendingPathComponent("new-installation")
        _ = try GameResourceInstaller.extract(zip, to: target, maxBytes: 3, fileCount: 2) { _ in }
        try FileManager.default.removeItem(at: zip)
        let update = try archive([("settings.ini", Data([4]), .file), ("vrs.txt", Data([5]), .file)], in: root)
        _ = try GameResourceInstaller.extract(update, to: target.appendingPathComponent("SAMP"), maxBytes: 2, fileCount: 2, merge: true) { _ in }
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("keep.bin")), Data([1]))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("SAMP/settings.ini")), Data([4]))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("SAMP/vrs.txt")), Data([5]))
    }
}
