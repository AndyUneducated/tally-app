import XCTest

/// The core path through the app: create, log, undo, open the detail page, and the detail
/// page's menu. Every test starts from an empty in-memory store, in English.
@MainActor
final class CoreFlowUITests: XCTestCase {
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = .light
        app.launch()
        return app
    }

    private func createProject(_ name: String, in app: XCUIApplication) {
        // Right after launch the first tap can land before the app is ready; tap again if the editor did not open.
        let newTile = app.buttons["tile-new"]
        XCTAssertTrue(newTile.waitForExistence(timeout: 5))
        let field = app.textFields["editor-name"]
        for _ in 0..<3 where !field.exists {
            if newTile.isHittable { newTile.tap() }
            _ = field.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(field.exists)
        field.typeText(name)
        app.buttons["editor-done"].tap()
        XCTAssertTrue(app.buttons["tile-\(name)"].waitForExistence(timeout: 5))
    }

    private func openDetail(of name: String, in app: XCUIApplication) {
        app.buttons["tile-\(name)"].press(forDuration: 1.0)
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))
    }

    private func historyRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(identifier: "history-row")
    }

    func testCreateLogUndoAndOpenDetail() {
        let app = launchApp()
        createProject("Cola", in: app)
        let tile = app.buttons["tile-Cola"]

        tile.tap()
        XCTAssertTrue(app.buttons["toast-undo"].waitForExistence(timeout: 5))
        XCTAssertTrue((tile.value as? String ?? "").contains("Today"))

        tile.tap()
        XCTAssertTrue((tile.value as? String ?? "").contains("×2"))

        app.buttons["toast-undo"].tap()
        XCTAssertFalse((tile.value as? String ?? "").contains("×2"))

        openDetail(of: "Cola", in: app)
        XCTAssertEqual(historyRows(app).count, 1)
        XCTAssertEqual(app.otherElements["detail-since-last"].value as? String, "Today")
    }

    func testAddPastEntryFromTheMenuOpensItsSheet() {
        let app = launchApp()
        createProject("Cola", in: app)
        openDetail(of: "Cola", in: app)
        XCTAssertEqual(historyRows(app).count, 0)

        app.buttons["detail-menu"].tap()
        app.buttons["detail-add-past"].tap()
        XCTAssertTrue(app.buttons["past-date-add"].waitForExistence(timeout: 5))
        app.buttons["past-date-add"].tap()

        // The entry exists and its sheet is open; closing the sheet shows it in the history.
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
        app.buttons["entry-done"].tap()
        XCTAssertTrue(historyRows(app).firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(historyRows(app).count, 1)
    }

    func testDeletingAnEntryFromTheHistoryNeedsConfirmation() {
        let app = launchApp()
        createProject("Cola", in: app)
        app.buttons["tile-Cola"].tap()
        XCTAssertTrue(app.buttons["toast-undo"].waitForExistence(timeout: 5))
        openDetail(of: "Cola", in: app)

        historyRows(app).firstMatch.swipeLeft()
        app.buttons["Delete"].tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(historyRows(app).count, 1)

        historyRows(app).firstMatch.swipeLeft()
        app.buttons["Delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No entries yet"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.otherElements["detail-since-last"].value as? String, "Not yet")
    }

    func testArchiveFromDetailThenRestoreInSettings() {
        let app = launchApp()
        createProject("Cola", in: app)
        openDetail(of: "Cola", in: app)

        app.buttons["detail-menu"].tap()
        app.buttons["detail-archive"].tap()
        app.alerts.buttons["Archive"].tap()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tile-Cola"].exists)

        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["restore-Cola"].waitForExistence(timeout: 5))
        app.buttons["restore-Cola"].tap()
        XCTAssertTrue(app.staticTexts["archived-empty"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tile-Cola"].waitForExistence(timeout: 5))
    }

    func testDeleteProjectFromDetailNamesTheEntryCount() {
        let app = launchApp()
        createProject("Cola", in: app)
        app.buttons["tile-Cola"].tap()
        XCTAssertTrue(app.buttons["toast-undo"].waitForExistence(timeout: 5))
        openDetail(of: "Cola", in: app)

        app.buttons["detail-menu"].tap()
        app.buttons["detail-delete"].tap()
        XCTAssertTrue(app.alerts.staticTexts["This will also delete 1 entry. This can't be undone."].waitForExistence(timeout: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tile-Cola"].exists)
    }
}
