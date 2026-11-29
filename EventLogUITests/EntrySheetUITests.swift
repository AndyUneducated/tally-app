import XCTest

@MainActor
final class EntrySheetUITests: XCTestCase {
    /// Field and option names the `-seedDemo` project uses, per language.
    private struct Names: Equatable {
        let headache, severity, medium, triggers, stress, medicine, pain, temperature, pills, lasted, location, temple, notes: String
        static let en = Names(headache: "Headache", severity: "Severity", medium: "Medium", triggers: "Triggers", stress: "Stress",
                              medicine: "Took medicine", pain: "Pain", temperature: "Temperature", pills: "Pills", lasted: "Lasted",
                              location: "Where", temple: "Temple", notes: "Notes")
        static let zh = Names(headache: "头疼", severity: "程度", medium: "中", triggers: "诱因", stress: "压力",
                              medicine: "吃药", pain: "疼痛", temperature: "体温", pills: "药量", lasted: "持续",
                              location: "部位", temple: "太阳穴", notes: "备注")
    }

    private func launch(chinese: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    /// Logs `project` with a tap, then opens the new entry's sheet from the project's history
    /// (the entry sheet is for editing past entries; touching and holding the tile closes the tray).
    private func openDetails(_ app: XCUIApplication, project: String) {
        let tile = app.buttons["tile-\(project)"]
        tile.tapWhenHittable()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        tile.press(forDuration: 1.0)
        let row = app.buttons.matching(identifier: "history-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
    }

    /// From a detail page back to the grid.
    private func goHome(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "task-7")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scroll(_ app: XCUIApplication, down: Int) {
        let sheet = app.scrollViews.firstMatch
        for _ in 0..<down { sheet.swipeUp(velocity: .slow) }
    }

    /// Top, middle and bottom of the long sheet.
    private func shootSheet(_ app: XCUIApplication, _ name: String) {
        shoot(app, "\(name)-1")
        scroll(app, down: 2); shoot(app, "\(name)-2")
        scroll(app, down: 3); shoot(app, "\(name)-3")
    }

    private func fillEverything(_ app: XCUIApplication, _ n: Names) {
        app.buttons["\(n.severity)-\(n.medium)"].tap()
        app.buttons["\(n.triggers)-\(n.stress)"].tap()
        app.buttons["\(n.medicine)-yes"].tap()
        app.buttons["\(n.pain)-7"].tap()
        let temperature = app.textFields["\(n.temperature)-number"]
        temperature.tap()
        temperature.typeText("38.5")
        app.buttons["keyboard-done"].tap()
        app.buttons["\(n.pills)-plus"].tap()
        app.buttons["\(n.pills)-plus"].tap()
        let wheels = app.pickerWheels
        wheels.element(boundBy: 0).swipeUp()
        wheels.element(boundBy: 1).swipeUp()
        app.buttons["\(n.location)-\(n.temple)"].tap()
        let notes = app.textViews["\(n.notes)-text"]
        notes.tap()
        notes.typeText(n == Names.zh ? "左眼后方" : "Behind the left eye")
        app.buttons["keyboard-done"].tap()
    }

    // MARK: - Screenshots (en/zh, light/dark)

    private func capture(chinese: Bool, dark: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")"
        let names = chinese ? Names.zh : Names.en
        let app = launch(chinese: chinese, dark: dark)
        openDetails(app, project: names.headache)
        shootSheet(app, "entry-unset-\(tag)")
        fillEverything(app, names)
        shootSheet(app, "entry-set-\(tag)")
        app.buttons["entry-done"].tap()
        goHome(app)

        app.buttons["tile-\(chinese ? "头晕" : "Dizzy")"].tap()
        XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
        shoot(app, "required-unset-\(tag)")
        app.buttons["\(names.severity)-\(names.medium)"].tap()
        shoot(app, "required-set-\(tag)")
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true) }
    func testScreensZhLight() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true) }

    // MARK: - Behavior

    func testControlsStartUnsetAndCanReturnToUnset() {
        let n = Names.en
        let app = launch()
        openDetails(app, project: n.headache)

        // Single choice: nothing selected at first; tap selects, tap again clears.
        let medium = app.buttons["\(n.severity)-\(n.medium)"]
        XCTAssertFalse(medium.isSelected)
        medium.tap(); XCTAssertTrue(medium.isSelected)
        medium.tap(); XCTAssertFalse(medium.isSelected)

        // Yes/no: both unselected; tap yes, then no replaces it, tap no clears.
        let yes = app.buttons["\(n.medicine)-yes"], no = app.buttons["\(n.medicine)-no"]
        XCTAssertFalse(yes.isSelected || no.isSelected)
        yes.tap(); XCTAssertTrue(yes.isSelected && !no.isSelected)
        no.tap(); XCTAssertTrue(no.isSelected && !yes.isSelected)
        no.tap(); XCTAssertFalse(yes.isSelected || no.isSelected)

        // Rating.
        let seven = app.buttons["\(n.pain)-7"]
        seven.tap(); XCTAssertTrue(seven.isSelected)
        seven.tap(); XCTAssertFalse(seven.isSelected)

        // Count: "None", plus -> 1, minus -> 0, minus disabled, clear -> "None".
        let count = app.staticTexts["\(n.pills)-count"]
        XCTAssertEqual(count.label, "None")
        app.buttons["\(n.pills)-plus"].tap(); XCTAssertEqual(count.label, "1")
        app.buttons["\(n.pills)-minus"].tap(); XCTAssertEqual(count.label, "0")
        XCTAssertFalse(app.buttons["\(n.pills)-minus"].isEnabled)
        app.buttons["\(n.pills)-clear"].tap(); XCTAssertEqual(count.label, "None")

        // Duration: unset shows no wheels; "Set" reveals them and writes nothing (no Clear button appears).
        let hours = app.descendants(matching: .any)["\(n.lasted)-hours"]
        XCTAssertFalse(hours.exists)
        app.buttons["\(n.lasted)-set"].tap()
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["\(n.lasted)-clear"].exists, "revealing the wheels stores nothing")

        // Number: a good value is kept (formatted), junk is not.
        let temperature = app.textFields["\(n.temperature)-number"]
        temperature.tap(); temperature.typeText("38.5")
        app.buttons["keyboard-done"].tap()
        XCTAssertEqual(temperature.value as? String, "38.5")
        temperature.tap(); temperature.typeText("..")
        app.buttons["keyboard-done"].tap()
        XCTAssertEqual(temperature.value as? String, "38.5", "unparseable text snaps back to the stored value")

        // Multi tag: add on the spot selects the new tag.
        app.buttons["\(n.triggers)-add"].tap()
        let alertField = app.alerts.textFields.firstMatch
        XCTAssertTrue(alertField.waitForExistence(timeout: 5))
        alertField.typeText("Noise")
        app.alerts.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["\(n.triggers)-Noise"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["\(n.triggers)-Noise"].isSelected)

        // Delete asks first.
        app.buttons["entry-delete"].tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.buttons["Cancel"].exists)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.buttons["Delete"].exists)
    }

    func testDeleteRemovesTheEntry() {
        let n = Names.en
        let app = launch()
        openDetails(app, project: n.headache)
        app.buttons["entry-delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No entries yet"].waitForExistence(timeout: 5))
        goHome(app)
        XCTAssertEqual(app.buttons["tile-\(n.headache)"].value as? String, "Never")
    }

    /// Typing a number and then emptying (or breaking) the box must not leave "Done" enabled.
    func testRequiredNumberBoxEmptiedOrBrokenKeepsDoneDisabled() {
        let app = launch()
        app.buttons["tile-Fever"].tapWhenHittable()
        let done = app.buttons["required-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertFalse(done.isEnabled)

        let box = app.textFields["Temperature-number"]
        box.tap()
        box.typeText("5")
        XCTAssertTrue(done.isEnabled)
        box.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertFalse(done.isEnabled, "an emptied box is unset")
        box.typeText("5")
        box.typeText(".")
        box.typeText(".")
        XCTAssertFalse(done.isEnabled, "junk text is not a filled field")
        XCTAssertFalse(app.buttons["tray-undo"].exists)
    }

    func testRequiredSheetBlocksDoneUntilFilledAndCancelCreatesNothing() {
        let n = Names.en
        let app = launch()
        let tile = app.buttons["tile-Dizzy"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertEqual(tile.value as? String, "Never")

        tile.tapWhenHittable()
        XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["required-done"].isEnabled)
        XCTAssertFalse(app.buttons["tray-undo"].exists)
        app.buttons["required-cancel"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Never")
        XCTAssertFalse(app.buttons["tray-undo"].exists)

        tile.tap()
        XCTAssertTrue(app.buttons["required-done"].waitForExistence(timeout: 5))
        app.buttons["\(n.severity)-\(n.medium)"].tap()
        XCTAssertTrue(app.buttons["required-done"].isEnabled)
        app.buttons["required-done"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Today")
    }
}
