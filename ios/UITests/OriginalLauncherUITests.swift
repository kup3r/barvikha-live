import XCTest

final class OriginalLauncherUITests: XCTestCase {
    func testLandscapeMainAndNineServerPicker() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Играть через ReSA"].waitForExistence(timeout: 15))
        let main = XCTAttachment(screenshot: app.screenshot())
        main.name = "original-main"
        main.lifetime = .keepAlways
        add(main)
        app.buttons["Выбор сервера"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Сервер Успенская"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Сервер Измайловская"].exists)
        let picker = XCTAttachment(screenshot: app.screenshot())
        picker.name = "original-servers"
        picker.lifetime = .keepAlways
        add(picker)
        app.buttons["Сервер Измайловская"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["selectedServer"].label.contains("ИЗМАЙЛОВСКАЯ"))
    }
}
