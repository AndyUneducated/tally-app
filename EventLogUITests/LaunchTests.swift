import XCTest

@MainActor
final class LaunchTests: XCTestCase {
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        // Fresh in-memory store and English, so the expected texts are stable.
        app.launchArguments += ["-inMemoryStore", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += ["-trayTimeScale", "5"]   // the tray's timeouts cannot race a step
        app.launch()
        return app
    }

    private func createProject(_ name: String, in app: XCUIApplication) {
        app.buttons["tile-new"].tapWhenHittable()
        let field = app.textFields["editor-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        app.buttons["editor-done"].tap()
    }


    func testEmptyHomeShowsOnlyNewTileAndHint() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Tap + to create your first project"].exists)
    }


    func testTapLogsAndUndoRemovesTheEntry() {
        let app = launchApp()
        createProject("Cola", in: app)
        let tile = app.buttons["tile-Cola"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Never")

        tile.tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Today")

        tile.tap()
        XCTAssertEqual(tile.value as? String, "Today ×2")

        app.buttons["tray-undo"].tap()
        XCTAssertEqual(tile.value as? String, "Today")
        XCTAssertFalse(app.buttons["tray-undo"].exists)
    }
}
