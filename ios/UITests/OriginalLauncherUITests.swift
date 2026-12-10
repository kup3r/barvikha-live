import XCTest

final class OriginalLauncherUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func tap(_ app: XCUIApplication, _ label: String) {
        let button = app.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: 10), label)
        button.tap()
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testLandscapeMainAndNineServerPicker() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.buttons["Играть"].waitForExistence(timeout: 15))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertGreaterThan(app.buttons["Новость 1"].frame.width / app.frame.width, 0.44)
        capture("original-main")
        tap(app, "Выбор сервера")
        XCTAssertTrue(app.buttons["serverCard_9"].waitForExistence(timeout: 5))
        for id in 1...9 { XCTAssertTrue(app.frame.contains(app.buttons["serverCard_\(id)"].frame)) }
        capture("original-servers")
        tap(app, "serverCard_6")
        XCTAssertTrue(app.buttons["selectedServer"].label.contains("ИЗМАЙЛОВСКАЯ"))
        tap(app, "Настройки"); capture("settings-client")
        XCTAssertTrue(app.textFields["settingsNickname"].exists)
        tap(app, "Вкладка Графика")
        let controls = XCTAttachment(string: app.debugDescription)
        controls.name = "graphics-controls-before-touch"; controls.lifetime = .keepAlways; add(controls)
        tap(app, "FPS 90"); capture("settings-graphics")
        XCTAssertTrue(app.buttons["FPS 90"].isSelected)
        tap(app, "Закрыть настройки")
        let closed = NSPredicate { _,_ in !app.buttons["Вкладка Клиент"].exists }
        expectation(for: closed, evaluatedWith: app); waitForExpectations(timeout: 5)
        tap(app, "Настройки"); tap(app, "Вкладка Графика")
        XCTAssertTrue(app.buttons["FPS 90"].isSelected)
        tap(app, "FPS 60"); tap(app, "Закрыть настройки")
        tap(app, "Магазин"); capture("store"); tap(app, "К оплате")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Понятно"].tap()
        tap(app, "Закрыть магазин")
        tap(app, "ЕЩЁ НОВОСТИ"); capture("more-news")
        tap(app, "Архив новостей 4"); capture("news-detail"); tap(app, "Закрыть статью")
        tap(app, "Закрыть новости")
        tap(app, "Играть"); capture("game-files")
        XCTAssertTrue(app.buttons["Установить полный кэш"].exists)
        tap(app, "Закрыть файлы игры")
    }
    func testInstallFullCacheAndVerify() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication(); app.launch()
        tap(app, "Играть"); tap(app, "Установить полный кэш")
        XCTAssertTrue(app.otherElements["gameDownloadProgress"].waitForExistence(timeout: 20) || !app.buttons["Играть"].isEnabled)
        capture("game-download-progress")
        let installed = NSPredicate { _,_ in app.buttons["Играть"].isEnabled }
        expectation(for: installed, evaluatedWith: app); waitForExpectations(timeout: 1500)
        tap(app, "Играть")
        XCTAssertTrue(app.buttons["Проверить файлы"].waitForExistence(timeout: 10))
        tap(app, "Проверить файлы")
        let verified = NSPredicate { _,_ in app.staticTexts["resourceStatus"].label.contains("Проверено: 545") }
        expectation(for: verified, evaluatedWith: app); waitForExpectations(timeout: 300)
        capture("game-files-verified")
        tap(app, "Переустановить полный кэш")
        tap(app, "Настройки"); tap(app, "Переустановить игру"); tap(app, "Отменить загрузку")
        let cancelled = NSPredicate { _,_ in !app.buttons["Отменить загрузку"].exists }
        expectation(for: cancelled, evaluatedWith: app); waitForExpectations(timeout: 60)
        XCTAssertTrue(app.buttons["Проверить файлы"].exists)
        tap(app, "Проверить файлы")
        expectation(for: verified, evaluatedWith: app); waitForExpectations(timeout: 300)
        capture("game-cancel-preserved-files")
        app.terminate(); app.launch(); tap(app, "Играть")
        XCTAssertTrue(app.buttons["Проверить файлы"].exists)
    }
}
