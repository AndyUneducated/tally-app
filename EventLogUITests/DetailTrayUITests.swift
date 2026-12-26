import XCTest

/// The detail tray after a tap: one field at once, all of them in place, undo, and staying put
/// while typing. English, in-memory store with the demo projects.
@MainActor
final class DetailTrayUITests: XCTestCase {
    /// `timeScale` multiplies the tray's 6 s / 4 s timeouts. The default (30 s / 20 s) keeps them
    /// out of every test that does not test them, so a slow step can never race a timer and a
    /// tray that disappears was closed by what the test did.
    private func launch(history: Bool = false, dark: Bool = false, timeScale: Double = 5) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo"] + (history ? ["-seedDemoHistory"] : [])
        app.launchArguments += ["-trayTimeScale", "\(timeScale)"]
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    /// A new project whose only field is an optional one of `type`, made in the project editor.
    private func createProject(_ app: XCUIApplication, name: String, field: String, type: String) {
        app.buttons["tile-new"].tapWhenHittable()
        let nameBox = app.textFields["editor-name"]
        XCTAssertTrue(nameBox.waitForExistence(timeout: 5))
        nameBox.typeText(name)
        app.buttons["add-field"].tap()
        let row = app.buttons["type-\(type)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let fieldName = app.alerts.textFields.firstMatch
        XCTAssertTrue(fieldName.waitForExistence(timeout: 5))
        fieldName.typeText(field)
        app.alerts.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["field-\(field)"].waitForExistence(timeout: 5))
        app.buttons["editor-done"].tap()
        XCTAssertTrue(app.buttons["tile-\(name)"].waitForExistence(timeout: 5))
    }

    /// Tap → the first optional field → a value → all fields → Done; the entry carries the value.
    func testTrayOffersTheFirstFieldThenAllOfThem() {
        let app = launch()
        let tile = app.buttons["tile-Headache"]
        tile.tapWhenHittable()
        XCTAssertTrue(app.descendants(matching: .any)["tray"].waitForExistence(timeout: 5))
        let medium = app.buttons["Severity-Medium"]
        XCTAssertTrue(medium.waitForExistence(timeout: 5), "the first optional field")
        XCTAssertFalse(app.buttons["Pain-7"].exists, "only one field while collapsed")
        XCTAssertEqual(app.buttons["tray-all"].label, "All 9 details")

        medium.tap()
        XCTAssertTrue(medium.isSelected)
        XCTAssertTrue(app.buttons["tray-undo"].exists, "the tray stays after a value")

        app.buttons["tray-all"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pain-7"].waitForExistence(timeout: 5), "every field")
        XCTAssertTrue(app.buttons["Severity-Medium"].isSelected, "the value chosen collapsed")
        app.buttons["tray-done"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForNonExistence(timeout: 5))

        app.openDetail(of: tile.tileProject)
        let row = app.buttons.matching(identifier: "history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Medium"), row.label)
    }

    /// A project without fields gets the strip; Undo puts the tile back as it was.
    func testStripUndoRestoresTheTile() {
        let app = launch(history: true)
        let tile = app.buttons["tile-Water"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        let before = tile.value as? String
        XCTAssertNotEqual(before, "Today")

        tile.tapWhenHittable()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tray-all"].exists, "nothing to fill in")
        XCTAssertEqual(tile.value as? String, "Today")
        app.buttons["tray-undo"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, before)
    }

    /// Rule 1: an untouched tray closes by itself; a touch (here a press on its title) stops that,
    /// and a value chosen afterwards starts the shorter wait. Timeouts halved: 3 s and 2 s.
    func testTouchStopsTheTimerAndAValueRestartsIt() {
        let app = launch(history: true, timeScale: 0.5)
        app.buttons["tile-Water"].tapWhenHittable()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 10), "untouched: closes by itself")

        app.buttons["tile-Headache"].tap()
        let title = app.staticTexts["Logged Headache"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.press(forDuration: 0.3)
        sleep(5)
        XCTAssertTrue(app.buttons["tray-undo"].exists, "touched: stays past its timeout")
        app.buttons["Severity-Medium"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 10), "a value: the shorter wait")
    }

    /// 0.6: a stationary hold longer than the time left must not close the tray under the finger:
    /// after half a second the hold counts as a touch. Timeouts halved (3 s untouched).
    func testAHoldLongerThanTheTimerKeepsTheTray() {
        let app = launch(history: true, timeScale: 0.5)
        app.buttons["tile-Headache"].tapWhenHittable()
        let title = app.staticTexts["Logged Headache"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.press(forDuration: 4.5)
        sleep(4)
        XCTAssertTrue(app.buttons["tray-undo"].exists, "held past its timeout: stays")
    }

    /// A value typed (saved outside any tap on a control) is not counted against the next
    /// touch: a press on the tray afterwards still stops the timer. Timeouts halved.
    func testTouchAfterTypingStillStopsTheTimer() {
        let app = launch(timeScale: 0.5)
        createProject(app, name: "Coffee", field: "Cups", type: "number")
        app.buttons["tile-Coffee"].tap()
        let box = app.textFields["Cups-number"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        box.typeText("2")
        app.buttons["keyboard-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.staticTexts["Logged Coffee"].press(forDuration: 0.3)
        sleep(4)   // past the 2 s wait the typed value started
        XCTAssertTrue(app.buttons["tray-undo"].exists, "the press counted as a touch")
    }

    /// Review focus 2: typing in the collapsed tray's number box, it outlasts its timeout.
    /// Timeouts halved (3 s, then 2 s after a value).
    func testTypingKeepsTheTrayOpen() {
        let app = launch(timeScale: 0.5)
        createProject(app, name: "Coffee", field: "Cups", type: "number")
        app.buttons["tile-Coffee"].tap()
        let box = app.textFields["Cups-number"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tray-all"].exists, "one field: no link")
        box.tap()
        box.typeText("2")
        // The keyboard and the tray's height must settle, not re-lay each other out without end.
        sleep(1)
        var frames: [CGRect] = []
        for _ in 0..<5 { frames.append(box.frame); usleep(500_000) }
        XCTAssertEqual(Set(frames.map { "\($0)" }).count, 1, "the tray keeps moving: \(frames)")
        sleep(2)   // 4.5 s since the tray appeared: past its 3 s
        XCTAssertTrue(app.buttons["tray-undo"].exists, "still open while typing")
        XCTAssertEqual(box.value as? String, "2")
        app.buttons["keyboard-done"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 10), "closes after the value's wait")
    }

    /// A duration's "Set" in the collapsed tray expands it with that field's wheels showing.
    func testDurationSetExpandsTheTray() {
        let app = launch(timeScale: 0.5)   // 3 s: the wait below is well past it
        createProject(app, name: "Nap", field: "Slept", type: "duration")
        app.buttons["tile-Nap"].tap()
        let set = app.buttons["Slept-set"]
        XCTAssertTrue(set.waitForExistence(timeout: 5))
        set.tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5), "expanded")
        XCTAssertTrue(app.descendants(matching: .any)["Slept-hours"].waitForExistence(timeout: 5), "the wheels show")
        XCTAssertFalse(app.buttons["Slept-clear"].exists, "revealing stores nothing")
        sleep(7)
        XCTAssertTrue(app.buttons["tray-done"].exists, "the expanded tray never closes by itself")
    }

    /// Logs Dizzy through its required-fields sheet; its tray offers the Notes box.
    private func logDizzy(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["tile-Dizzy"].tapWhenHittable()
        XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
        app.buttons["Severity-Medium"].tap()
        app.buttons["required-done"].tap()
        let notes = app.textViews["Notes-text"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        return notes
    }

    /// A long note in the collapsed tray: the box keeps its height (scrolling inside), and once
    /// editing ends "All n details" is still on screen and tappable.
    func testLongNoteKeepsTheTrayWhole() {
        let app = launch()
        let notes = logDizzy(app)
        notes.tap()
        notes.typeText("one\ntwo\nthree\nfour\nfive\nsix")
        app.buttons["keyboard-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let all = app.buttons["tray-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        XCTAssertTrue(all.isHittable, "All n details stays on screen")
        all.tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
    }

    /// The sheet's own panning still works on the collapsed tray: dragged up it expands.
    func testDraggingTheTrayUpExpandsIt() {
        let app = launch()
        app.buttons["tile-Headache"].tapWhenHittable()
        let title = app.staticTexts["Logged Headache"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -500)))
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5), "expanded")
        XCTAssertTrue(app.buttons["Pain-7"].waitForExistence(timeout: 5))
    }

    /// Dragged down, the collapsed tray closes; the entry stays logged.
    func testDraggingTheTrayDownClosesIt() {
        let app = launch()
        let tile = app.buttons["tile-Headache"]
        tile.tapWhenHittable()
        let title = app.staticTexts["Logged Headache"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 400)))
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 5), "closed")
        XCTAssertEqual(tile.value as? String, "Today")
    }

    /// While typing in the collapsed tray, a tap on another tile either logs it (iPad) or, where the
    /// system dims the grid behind the keyboard (iPhone, iOS 27.2), only closes the tray. Then the
    /// next tap logs. Either way what was typed is kept and nothing is logged by mistake.
    func testTileTapWhileTypingInTheTray() {
        let app = launch()
        let notes = logDizzy(app)
        notes.tap()
        notes.typeText("Hi")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let headache = app.buttons["tile-Headache"]
        XCTAssertEqual(headache.value as? String, "Never")
        // By position: under the dimming XCTest finds no "hit point" for the tile itself.
        let frame = headache.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        let logged = app.staticTexts["Logged Headache"]
        if !logged.waitForExistence(timeout: 5) {
            XCTAssertFalse(app.buttons["tray-undo"].exists, "the tray closed")
            XCTAssertEqual(headache.value as? String, "Never", "nothing logged by mistake")
            headache.tapWhenHittable()
            XCTAssertTrue(logged.waitForExistence(timeout: 5), "the next tap logs")
        }
        XCTAssertEqual(headache.value as? String, "Today")
        app.buttons["tray-undo"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 5))
        app.openDetail(of: "Dizzy")
        // The history (below the statistics) leaves text out; the entry's own sheet shows it.
        let row = app.buttons.matching(identifier: "history-row").firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tapWhenHittable()
        let kept = app.textViews["Notes-text"]
        for _ in 0..<6 where !kept.exists { app.swipeUp() }
        XCTAssertEqual(kept.value as? String, "Hi", "what was typed is kept")
    }

    /// Review focus 5: one sheet at a time. A tile with required fields tapped under the tray
    /// swaps the tray for the required-fields sheet; "Log" there ends in the tray; touching and
    /// holding a tile closes the tray for the detail page.
    func testSheetsTakeTurnsWithTheTray() {
        let app = launch()
        app.buttons["tile-Headache"].tapWhenHittable()
        XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))

        app.buttons["tile-Dizzy"].tap()
        XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 5))
        app.buttons["Severity-Medium"].tap()
        app.buttons["required-done"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5), "the required sheet ends in the tray")
        XCTAssertTrue(app.buttons["required-done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.textViews["Notes-text"].exists, "its first optional field")
        XCTAssertEqual(app.buttons["tray-all"].label, "All 2 details")

        // The timers are stretched (30 s), so only opening the editor can have closed the tray.
        app.openDetail(of: "Headache")
        XCTAssertTrue(app.buttons["tray-undo"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["tile-Dizzy"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tray-undo"].exists)
        XCTAssertFalse(app.buttons["required-done"].exists)

        // Review focus 4: every field required: no field of its own, only the link.
        app.buttons["tile-Fever"].tap()
        let temperature = app.textFields["Temperature-number"]
        XCTAssertTrue(temperature.waitForExistence(timeout: 5))
        temperature.tap()
        temperature.typeText("38.5")
        app.buttons["required-done"].tap()
        XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["tray-all"].label, "1 detail")
        XCTAssertFalse(app.textFields["Temperature-number"].exists, "no field control while collapsed")
    }

    /// Screens of the tray to look at (set `TEST_RUNNER_SCREENSHOTS=1`; folder `task-1`).
    func testTrayScreens() throws {
        try Screenshots.requireEnabled()
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            let app = launch(history: true, dark: dark)
            app.buttons["tile-Water"].tapWhenHittable()
            XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
            sleep(1); shoot(app, "strip-\(tag)")
            app.buttons["tile-Headache"].tap()
            XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
            sleep(1); shoot(app, "collapsed-\(tag)")
            // The grid keeps room for the tray: its last tiles scroll clear of it.
            app.swipeUp(); app.swipeUp()
            sleep(1); shoot(app, "grid-bottom-\(tag)")
            app.buttons["Severity-Medium"].tap()
            sleep(1); shoot(app, "value-\(tag)")
            app.buttons["tray-all"].tap()
            XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
            sleep(1); shoot(app, "expanded-\(tag)")
            app.buttons["tray-done"].tap()
            shoot(app, "expanded-closing-\(tag)")
            app.buttons["tile-Dizzy"].tap()
            XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
            app.buttons["Severity-Medium"].tap()
            app.buttons["required-done"].tap()
            XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
            sleep(1); shoot(app, "after-required-\(tag)")
            app.textViews["Notes-text"].tap()
            app.typeText("Hi")
            sleep(2); shoot(app, "keyboard-\(tag)")
            app.typeText("\ntwo\nthree\nfour\nfive\nsix")
            sleep(1); shoot(app, "long-note-typing-\(tag)")
            app.buttons["keyboard-done"].tap()
            sleep(1); shoot(app, "keyboard-gone-\(tag)")
            // The grid scrolled to the bottom, then the tray dragged away.
            app.swipeUp(); app.swipeUp()
            sleep(1); shoot(app, "grid-bottom-before-close-\(tag)")
            let title = app.staticTexts["Logged Dizzy"]
            let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 400)))
            sleep(1); shoot(app, "grid-bottom-after-close-\(tag)")
            app.terminate()
        }
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "task-1")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
