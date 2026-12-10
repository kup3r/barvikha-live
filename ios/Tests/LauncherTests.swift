import XCTest
import UIKit
@testable import BarvikhaLauncher

final class LauncherTests: XCTestCase {
    func testOriginalArtworkAndFontsLoadFromApplicationBundle() {
        let names = ["background_left_part", "background_right_part", "background_donate", "play_button_enabled", "original_news_0", "original_news_1", "original_news_2"]
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        for name in names + words.map({ "server_icon_\($0)" }) {
            XCTAssertNotNil(UIImage(named: name), "Missing artwork: \(name)")
        }
        XCTAssertNotNil(UIFont(name: "TTNorms-Bold", size: 14))
        XCTAssertNotNil(UIFont(name: "TTNorms-ExtraLight", size: 14))
    }
    func testReSAJoinLinkSelectsExactServerWithoutCredentials() throws {
        let server = Server(id: 6, name: "Измайловская", host: "80.66.71.42", port: 5125)
        let url = try XCTUnwrap(ExternalClient.joinLink(for: server))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "resa")
        XCTAssertEqual(parts.host, "connect")
        XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "host", value: "80.66.71.42"), URLQueryItem(name: "port", value: "5125")])
    }
    func testReSAJoinLinkRejectsInvalidServer() {
        for host in ["256.1.1.1", "80.66.71.10&port=1", "80.66.71", "80.66.71.10\n"] {
            XCTAssertNil(ExternalClient.joinLink(for: Server(id: 1, name: "test", host: host, port: 5125)))
        }
        XCTAssertNil(ExternalClient.joinLink(for: Server(id: 1, name: "test", host: "80.66.71.10", port: 65536)))
    }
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
