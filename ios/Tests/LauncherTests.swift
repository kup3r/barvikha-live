import XCTest
@testable import BarvikhaLauncher

final class LauncherTests: XCTestCase {
    func testNicknameRejectsPathsAndInvalidNames() {
        XCTAssertTrue(LauncherValidation.validNickname("Name_Surname"))
        for value in ["", "ab", "../Player", "Имя_Фамилия", "Name\nSurname", "Name\n", "1Player", String(repeating: "a", count: 25)] {
            XCTAssertFalse(LauncherValidation.validNickname(value), value)
        }
    }
    func testServerMatchesAddressRatherThanArrayIndex() {
        let server = Server(id: 1, name: "Северная", host: "80.66.71.10", port: 5125)
        let list = [RemoteServer(address: "80.66.71.13:5125", players: 99, maxplayers: 850),
                    RemoteServer(address: server.address, players: 6, maxplayers: 850)]
        XCTAssertEqual(LauncherValidation.serverInfo(server, in: list)?.players, 6)
    }
    func testIOSRejectsAndroidPackagesAndCleartextURLs() throws {
        let hash = String(repeating: "a", count: 64)
        XCTAssertThrowsError(try LauncherValidation.validate(CachePackage(version: 1, url: URL(string: "https://example.com/cache.zip")!, bytes: 10, sha256: hash, platform: "android-legacy")))
        XCTAssertThrowsError(try LauncherValidation.validate(CachePackage(version: 1, url: URL(string: "http://example.com/cache.zip")!, bytes: 10, sha256: hash, platform: "ios")))
    }
    func testStreamingSHA256() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try LauncherValidation.sha256(of: file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
