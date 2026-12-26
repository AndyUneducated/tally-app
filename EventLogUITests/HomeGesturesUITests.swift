import XCTest

/// The home grid's gestures (0.6.12): a tap logs, a swipe left shows "Edit", touch and hold drags
/// a tile to another place. And the editor's way to the project's history and statistics.
final class HomeGesturesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo", "-trayTimeScale", "5",
                                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = .light
        app.launch()
        return app
    }

    /// Project names in grid order (top to bottom, left to right).
    private func order(_ app: XCUIApplication) -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' AND NOT identifier BEGINSWITH 'tile-edit-' AND NOT identifier BEGINSWITH 'tile-history-' AND identifier != 'tile-new'"))
            .allElementsBoundByIndex
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map { $0.tileProject }
    }

    func testSwipeLeftShowsEditWithoutLogging() {
        let app = launch()
        let tile = app.buttons["tile-Dizzy"]
        tile.tapWhenHittable(timeout: 15)
        // A required field: the tap asks for it (the tap still logs, not the swipe).
        XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
        app.buttons["required-cancel"].tap()
        XCTAssertEqual(tile.value as? String, "Never")

        tile.swipeLeft()
        let edit = app.buttons["tile-edit-Dizzy"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "the swipe shows Edit")
        for _ in 0..<30 where edit.frame.width < 60 { usleep(100_000) }
        XCTAssertFalse(app.buttons["required-cancel"].exists, "a swipe never logs")

        // While open, a tap on the tile closes it instead of logging.
        tile.tap()
        XCTAssertTrue(edit.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["required-cancel"].exists)
        XCTAssertEqual(tile.value as? String, "Never")

        // Edit opens the editor; a required detail carries its mark.
        app.openEditor(of: "Dizzy")
        XCTAssertTrue(app.descendants(matching: .any)["field-required-mark"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "field-required-mark").count, 1, "Severity only")
        XCTAssertTrue(app.staticTexts["Details"].exists, "the section is just “Details”")
        XCTAssertFalse(app.staticTexts["Details (optional)"].exists)
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.buttons["editor-cancel"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Never")
    }

    func testSwipeOffersHistory() {
        let app = launch()
        let tile = app.buttons["tile-Headache"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        let history = app.buttons["tile-history-Headache"]
        for _ in 0..<3 where !(history.exists && history.isHittable) {
            tile.swipeLeft()
            _ = history.waitForExistence(timeout: 2)
        }
        for _ in 0..<30 where history.frame.width < 60 { usleep(100_000) }
        usleep(300_000)
        history.tap()
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5), "straight to the project's page")
        XCTAssertTrue(app.navigationBars["Headache"].exists)
    }

    func testEditorOpensHistoryAndStatistics() {
        let app = launch()
        app.openDetail(of: "Headache")
        XCTAssertTrue(app.navigationBars["Headache"].exists)
        // Back is the home screen: the editor closed on the way.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["tile-Headache"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["editor-name"].exists)
    }

    func testUnsavedEditsAreAskedAboutBeforeLeavingForHistory() {
        let app = launch()
        app.openEditor(of: "Fever")
        let name = app.textFields["editor-name"]
        name.tap()
        name.typeText("!")
        app.buttons["editor-details"].tap()
        XCTAssertTrue(app.alerts.buttons["Keep editing"].waitForExistence(timeout: 5))
        app.alerts.buttons["Keep editing"].tap()
        XCTAssertTrue(name.exists, "still editing")
        app.buttons["editor-details"].tap()
        app.alerts.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Fever"].exists, "the edit was discarded")
    }

    func testFieldPageHasNoLockOrFootnotes() {
        let app = launch()
        // Log Headache once with Severity, so that detail has an entry.
        app.buttons["tile-Headache"].tapWhenHittable(timeout: 15)
        let medium = app.buttons["Severity-Medium"]
        XCTAssertTrue(medium.waitForExistence(timeout: 5))
        medium.tap()
        app.openEditor(of: "Headache")
        app.buttons["field-Severity"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["field-type-locked"].waitForExistence(timeout: 5))
        for gone in ["Entries exist, so the type is locked.",
                     "A hidden detail isn't shown when you log. Its entries are kept.",
                     "Changes are saved when you tap Done."] {
            XCTAssertFalse(app.staticTexts[gone].exists, gone)
        }
        XCTAssertFalse(app.images["lock.fill"].exists)
    }

    func testTouchAndHoldDragsATileToAnotherPlace() {
        let app = launch()
        let first = app.buttons["tile-Headache"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let before = order(app)
        XCTAssertEqual(before.first, "Headache")
        let target = app.buttons["tile-\(before[2])"]
        first.press(forDuration: 1.2, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.8)
        let moved = NSPredicate { _, _ in self.order(app).firstIndex(of: "Headache") == 2 }
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "order is now \(order(app))")
        XCTAssertEqual(first.value as? String, "Never", "dragging never logs")
    }
}
