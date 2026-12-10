import XCTest

final class OriginalLauncherUITests: XCTestCase {
    func testLandscapeMainAndNineServerPicker() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Играть через ReSA"].waitForExistence(timeout: 15))
        let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
        expectation(for: landscape, evaluatedWith: app)
        waitForExpectations(timeout: 10)
        let main = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        main.name = "original-main"
        main.lifetime = .keepAlways
        add(main)
        app.buttons["Выбор сервера"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["serverCard_9"].waitForExistence(timeout: 5))
        for id in 1...9 {
            XCTAssertTrue(app.frame.contains(app.buttons["serverCard_\(id)"].frame))
        }
        let picker = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picker.name = "original-servers"
        picker.lifetime = .keepAlways
        add(picker)
        app.buttons["serverCard_6"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["selectedServer"].label.contains("ИЗМАЙЛОВСКАЯ"))
    }
}
