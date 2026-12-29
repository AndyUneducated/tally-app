import XCTest

/// The home grid's gestures: a tap logs, a swipe left shows "Details" (a full swipe opens them at
/// once), touch and hold lifts a tile, which the others make room for as it is dragged.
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
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' AND NOT identifier BEGINSWITH 'tile-detail-' AND NOT identifier BEGINSWITH 'tile-past-' AND identifier != 'tile-new'"))
            .allElementsBoundByIndex
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map { $0.tileProject }
    }

    func testSwipeLeftShowsDetailsWithoutLogging() {
        let app = launch()
        let tile = app.buttons["tile-Dizzy"]
        tile.tapWhenHittable(timeout: 15)
        // A required field: the tap asks for it (the tap still logs, not the swipe).
        XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
        app.buttons["required-cancel"].tap()
        XCTAssertEqual(tile.value as? String, "Never")

        tile.swipeLeftPartway()
        let details = app.buttons["tile-detail-Dizzy"]
        XCTAssertTrue(details.waitForExistence(timeout: 5), "the swipe shows Details")
        for _ in 0..<30 where details.frame.width < 60 { usleep(100_000) }
        XCTAssertEqual(details.label, "Details")
        XCTAssertFalse(app.buttons["tile-edit-Dizzy"].exists, "one button only")
        XCTAssertFalse(app.buttons["required-cancel"].exists, "a swipe never logs")
        XCTAssertFalse(app.buttons["detail-menu"].exists, "a short swipe only shows the button")

        // While open, a tap on the tile closes it instead of logging.
        tile.tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["required-cancel"].exists)
        XCTAssertEqual(tile.value as? String, "Never")

        // The editor is on the project's page; a required detail carries its mark.
        app.openEditor(of: "Dizzy")
        XCTAssertTrue(app.descendants(matching: .any)["field-required-mark"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "field-required-mark").count, 1, "Severity only")
        XCTAssertTrue(app.staticTexts["Details"].exists, "the section is just “Details”")
        XCTAssertFalse(app.staticTexts["Details (optional)"].exists)
        XCTAssertFalse(app.buttons["editor-details"].exists, "the page is right under the editor")
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.buttons["editor-cancel"].waitForNonExistence(timeout: 5))
        app.backToHome()
        XCTAssertEqual(tile.value as? String, "Never")
    }

    func testDetailsButtonOpensTheProjectsPage() {
        let app = launch()
        app.openDetail(of: "Headache")
        XCTAssertTrue(app.navigationBars["Headache"].exists)
        app.backToHome()
        XCTAssertFalse(app.buttons["tile-detail-Headache"].exists, "the tile is closed again")
        XCTAssertEqual(app.buttons["tile-Headache"].value as? String, "Never", "nothing was logged")
    }

    func testFullSwipeOpensTheProjectsPageAtOnce() {
        let app = launch()
        let tile = app.buttons["tile-Headache"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        let from = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        let to = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5), "no tap needed")
        XCTAssertTrue(app.navigationBars["Headache"].exists)
        app.backToHome()
        XCTAssertFalse(app.buttons["tile-detail-Headache"].exists, "the tile is closed again")
        XCTAssertEqual(tile.value as? String, "Never", "nothing was logged")
        // The plain fast swipe of a list does the same.
        tile.swipeLeft()
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        app.backToHome()
        // And the tile still logs on a tap.
        tile.tap()
        XCTAssertTrue(app.buttons["Severity-Medium"].waitForExistence(timeout: 5), "the tap logged and its tray is up")
    }

    func testEditorIsOnTheProjectsPage() {
        let app = launch()
        app.openEditor(of: "Fever")
        let name = app.textFields["editor-name"]
        name.tap()
        name.typeText("!")
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.alerts.buttons["Keep editing"].waitForExistence(timeout: 5))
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
        var expected = before
        expected.insert(expected.removeFirst(), at: 2)
        let moved = NSPredicate { _, _ in self.order(app) == expected }
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "order is now \(order(app)), not \(expected)")
        XCTAssertEqual(first.value as? String, "Never", "dragging never logs")
        XCTAssertFalse(app.buttons["Severity-Medium"].exists, "no tray: nothing was logged")

        // The order is saved: the same after the app comes back from the background.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertEqual(order(app), expected)
    }

    /// Twenty projects, two screens of them: held at the bottom edge, a tile scrolls the grid
    /// and can be put down among tiles that were out of sight.
    func testAHeldTileScrollsTheGridAtTheBottomEdge() {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedManyProjects", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = .light
        app.launch()
        let first = app.buttons["tile-P01"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let last = app.buttons["tile-P20"]
        XCTAssertFalse(last.exists && last.isHittable, "the last tile starts out of sight")
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.97))
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.0, thenDragTo: edge, withVelocity: .default, thenHoldForDuration: 4)
        XCTAssertTrue(last.waitForExistence(timeout: 5), "the grid scrolled to its end")
        XCTAssertTrue(last.isHittable)
        // Put down far from where it was, and nothing else changed its order.
        let names = order(app)
        let place = names.firstIndex(of: "P01") ?? -1
        XCTAssertGreaterThanOrEqual(place, 14, "P01 went down among the last tiles: \(names)")
        XCTAssertEqual(names.filter { $0 != "P01" }, (2...20).map { "P" + ($0 < 10 ? "0" : "") + String($0) })
    }

    /// A page pushed over the grid and closed again (the tiles were away meanwhile), a swipe to
    /// either side: a tile can still be picked up afterwards.
    func testATileCanStillBeDraggedAfterSwipesAndAVisitToItsPage() {
        let app = launch()
        let first = app.buttons["tile-Headache"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let before = order(app)
        app.openDetail(of: "Headache")
        app.backToHome()
        first.swipeRightPartway()
        XCTAssertTrue(app.buttons["tile-past-Headache"].waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.buttons["tile-past-Headache"].waitForNonExistence(timeout: 5))
        first.swipeLeftPartway()
        XCTAssertTrue(app.buttons["tile-detail-Headache"].waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.buttons["tile-detail-Headache"].waitForNonExistence(timeout: 5))

        let target = app.buttons["tile-\(before[2])"]
        first.press(forDuration: 1.2, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.8)
        var expected = before
        expected.insert(expected.removeFirst(), at: 2)
        let moved = NSPredicate { _, _ in self.order(app) == expected }
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "order is now \(order(app)), not \(expected)")
        XCTAssertEqual(first.value as? String, "Never", "nothing was logged on the way")
    }

    func testSwipeRightShowsLogPastWhichAddsAnEntryOnAnEarlierDay() {
        let app = launch()
        let tile = app.buttons["tile-Headache"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.swipeRightPartway()
        let past = app.buttons["tile-past-Headache"]
        XCTAssertTrue(past.waitForExistence(timeout: 5), "the swipe shows Log past")
        for _ in 0..<30 where past.frame.width < 60 { usleep(100_000) }
        XCTAssertEqual(past.label, "Log past")
        XCTAssertFalse(app.buttons["tile-detail-Headache"].exists, "one button a side")
        XCTAssertFalse(app.buttons["past-date-add"].exists, "a short swipe only shows the button")
        XCTAssertEqual(tile.value as? String, "Never", "a swipe never logs")
        usleep(300_000)
        past.tap()

        // The date first; cancelled, nothing is logged and the tile is closed again.
        XCTAssertTrue(app.buttons["past-date-cancel"].waitForExistence(timeout: 5))
        app.buttons["past-date-cancel"].tap()
        XCTAssertTrue(app.buttons["past-date-cancel"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(past.exists)
        XCTAssertEqual(tile.value as? String, "Never")

        // A full swipe right goes straight to the date. Added (today, the picker's start), the
        // entry's own sheet opens; closed, the tile shows it.
        tile.swipeRight()
        XCTAssertTrue(app.buttons["past-date-add"].waitForExistence(timeout: 5), "no tap needed")
        app.buttons["past-date-add"].tap()
        let done = app.buttons["entry-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8), "the new entry opens")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        let logged = NSPredicate(format: "value != 'Never'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: logged, object: tile)], timeout: 5), .completed)
    }

    /// A project with a required detail asks for it before the past entry is made.
    func testLogPastAsksForRequiredDetailsFirst() {
        let app = launch()
        let tile = app.buttons["tile-Dizzy"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.swipeRight()
        XCTAssertTrue(app.buttons["past-date-add"].waitForExistence(timeout: 5))
        app.buttons["past-date-add"].tap()
        XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 8), "the required detail is asked for")
        app.buttons["required-cancel"].tap()
        XCTAssertTrue(app.buttons["required-cancel"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Never", "cancelled: nothing was logged")
    }

    func testTouchAndHoldWithoutMovingChangesNothing() {
        let app = launch()
        let first = app.buttons["tile-Headache"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let before = order(app)
        first.press(forDuration: 1.0)
        usleep(600_000)
        XCTAssertEqual(order(app), before)
        XCTAssertEqual(first.value as? String, "Never", "a hold never logs")
        XCTAssertFalse(app.buttons["Severity-Medium"].exists, "no tray: nothing was logged")
        // Put down, the tile takes a tap again.
        first.tap()
        XCTAssertTrue(app.buttons["Severity-Medium"].waitForExistence(timeout: 5), "the tap logged and its tray is up")
    }
}
