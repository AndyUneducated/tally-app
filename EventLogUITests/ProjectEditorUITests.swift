import XCTest

@MainActor
final class ProjectEditorUITests: XCTestCase {
    private struct Names {
        let project, price, unit, shop, optionA, optionB, add, severity, medium, pills: String
        static let en = Names(project: "Haircut", price: "Price", unit: "$", shop: "Barber", optionA: "Joe", optionB: "Sam",
                              add: "Add", severity: "Severity", medium: "Medium", pills: "Pills")
        static let zh = Names(project: "理发", price: "价格", unit: "元", shop: "理发店", optionA: "A店", optionB: "B店",
                              add: "添加", severity: "程度", medium: "中", pills: "药量")
    }

    private func launch(chinese: Bool = false, dark: Bool = false, seed: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore"] + (seed ? ["-seedDemo"] : [])
        app.launchArguments += ["-trayTimeScale", "5"]   // the tray's timeouts cannot race a step
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "task-8")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func addField(_ app: XCUIApplication, type: String, name: String, _ n: Names) {
        app.buttons["add-field"].tap()
        let row = app.buttons["type-\(type)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        app.alerts.buttons[n.add].tap()
        XCTAssertTrue(app.buttons["field-\(name)"].waitForExistence(timeout: 5))
    }

    private func closeKeyboard(_ app: XCUIApplication) {
        guard app.keyboards.count > 0 else { return }
        app.typeText("\n")
        if app.keyboards.count > 0 { app.swipeDown() }
    }

    // MARK: - New project

    func testNameOnlyCreatesAProjectOneTapLogsAndDoneNeedsAName() {
        let app = launch()
        app.buttons["tile-new"].tapWhenHittable()
        let name = app.textFields["editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the name box has focus")
        XCTAssertFalse(app.buttons["editor-done"].isEnabled)
        name.typeText("   ")
        XCTAssertFalse(app.buttons["editor-done"].isEnabled, "blank is not a name")
        name.typeText("Haircut")
        XCTAssertTrue(app.buttons["editor-done"].isEnabled)
        app.buttons["editor-done"].tap()

        let tile = app.buttons["tile-Haircut"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5), "no fields, so one tap logs")
        XCTAssertEqual(tile.value as? String, "Today")
    }

    func testOptionsAreKeptWithoutPressingReturn() {
        let app = launch()
        app.buttons["tile-new"].tapWhenHittable()
        let name = app.textFields["editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Coffee")
        closeKeyboard(app)
        addField(app, type: "singleChoice", name: "Size", .en)
        app.buttons["field-Size"].tap()
        let input = app.textFields["option-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Small\n")
        input.typeText("Large")   // no Return: straight to Back
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["field-Size"].waitForExistence(timeout: 5))
        app.buttons["field-Size"].tap()
        XCTAssertTrue(app.textFields["option-Small"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["option-Large"].exists, "typed text is kept when leaving without Return")
        closeKeyboard(app)
        shoot(app, "options-handles")

        // Renaming, then Back without Return, keeps the new name.
        let small = app.textFields["option-Small"]
        small.tap()
        small.typeText(" cup")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["field-Size"].waitForExistence(timeout: 5))
        app.buttons["field-Size"].tap()
        XCTAssertTrue(app.textFields["option-Small cup"].waitForExistence(timeout: 5))
    }

    func testCancelWithNothingChangedClosesAtOnce() {
        let app = launch()
        app.buttons["tile-new"].tapWhenHittable()
        XCTAssertTrue(app.buttons["editor-cancel"].waitForExistence(timeout: 5))
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Discard"].exists)
    }

    func testCancelLeavesNoTileBehind() {
        let app = launch()
        app.buttons["tile-new"].tapWhenHittable()
        let name = app.textFields["editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Halfway")
        app.buttons["add-field"].tap()
        app.buttons["type-text"].tap()
        let alertField = app.alerts.textFields.firstMatch
        XCTAssertTrue(alertField.waitForExistence(timeout: 5))
        alertField.typeText("Note")
        app.alerts.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["field-Note"].waitForExistence(timeout: 5))
        app.buttons["editor-cancel"].tap()
        let keep = app.buttons["Keep editing"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "unsaved changes ask before they are thrown away")
        keep.tap()
        XCTAssertTrue(app.buttons["field-Note"].waitForExistence(timeout: 5))
        app.buttons["editor-cancel"].tap()
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["tile-new"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tile-Halfway"].exists)
        XCTAssertTrue(app.staticTexts["Tap + to create your first project"].exists)
    }

    // MARK: - The whole story, with screenshots

    private func story(chinese: Bool, dark: Bool) {
        let n = chinese ? Names.zh : Names.en
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")"
        let app = launch(chinese: chinese, dark: dark)

        app.buttons["tile-new"].tapWhenHittable()
        let name = app.textFields["editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        closeKeyboard(app)
        shoot(app, "new-empty-\(tag)")
        name.tap()
        name.typeText(n.project)
        closeKeyboard(app)

        // Price: a number with a unit and no decimals.
        addField(app, type: "number", name: n.price, n)
        app.buttons["field-\(n.price)"].tap()
        let unit = app.textFields["field-unit"]
        XCTAssertTrue(unit.waitForExistence(timeout: 5))
        unit.tap(); unit.typeText(n.unit)
        closeKeyboard(app)
        let stepper = app.steppers["field-decimals-stepper"]
        stepper.buttons.element(boundBy: 0).tap()
        stepper.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(app.staticTexts["field-decimals"].label, "0")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Shop: single choice with two options.
        addField(app, type: "singleChoice", name: n.shop, n)
        app.buttons["field-\(n.shop)"].tap()
        let option = app.textFields["option-input"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        option.typeText("\(n.optionA)\n")
        option.typeText("\(n.optionB)\n")
        XCTAssertTrue(app.textFields["option-\(n.optionA)"].exists)
        XCTAssertTrue(app.textFields["option-\(n.optionB)"].exists)
        shoot(app, "field-single-choice-\(tag)")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        closeKeyboard(app)
        shoot(app, "new-two-fields-\(tag)")
        app.buttons["editor-done"].tap()

        // The tile logs on one tap (no required fields); the tray's "All 2 details" leads to the
        // two new fields.
        let tile = app.buttons["tile-\(n.project)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let all = app.buttons["tray-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
        let price = app.textFields["\(n.price)-number"]
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        price.tap(); price.typeText("20")
        app.buttons["keyboard-done"].tap()
        app.buttons["\(n.shop)-\(n.optionA)"].tap()
        app.buttons["tray-done"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForNonExistence(timeout: 5))

        // Back in the editor, the field that now has data is locked.
        app.buttons["edit-toggle"].tap()
        tile.tap()
        XCTAssertTrue(app.buttons["field-\(n.price)"].waitForExistence(timeout: 5))
        app.buttons["field-\(n.price)"].tap()
        XCTAssertTrue(app.otherElements["field-type-locked"].waitForExistence(timeout: 5) || app.staticTexts["field-type-locked"].exists
                      || app.descendants(matching: .any)["field-type-locked"].exists)
        XCTAssertTrue(app.buttons["field-delete"].exists, "a detail with entries can be deleted, after a confirmation")
        XCTAssertFalse(app.buttons["field-type"].exists)
        shoot(app, "field-locked-type-\(tag)")
    }

    func testStoryEnLight() throws { try Screenshots.requireEnabled(); story(chinese: false, dark: false) }
    func testStoryZhDark() throws { try Screenshots.requireEnabled(); story(chinese: true, dark: true) }

    // MARK: - Fields with and without data

    func testFieldWithDataIsLockedAndFieldWithoutDataCanBeDeleted() {
        let n = Names.en
        let app = launch(seed: true)
        // The tray offers the first optional field at once.
        app.buttons["tile-Headache"].tapWhenHittable()
        let medium = app.buttons["\(n.severity)-\(n.medium)"]
        XCTAssertTrue(medium.waitForExistence(timeout: 5))
        medium.tap()

        app.buttons["edit-toggle"].tap()
        app.buttons["tile-Headache"].tap()
        let severity = app.buttons["field-\(n.severity)"]
        XCTAssertTrue(severity.waitForExistence(timeout: 5))
        severity.tap()
        XCTAssertTrue(app.descendants(matching: .any)["field-type-locked"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["field-delete"].exists, "a detail with entries can be deleted, after a confirmation")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch.exists, "levels with entries can be reordered")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let pills = app.buttons["field-\(n.pills)"]
        pills.tap()
        XCTAssertTrue(app.descendants(matching: .any)["field-type"].waitForExistence(timeout: 5))
        app.buttons["field-delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["field-\(n.severity)"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["field-\(n.pills)"].exists)
        app.buttons["editor-cancel"].tap()
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["editor-cancel"].waitForNonExistence(timeout: 5))

        // Cancel discarded the deletion.
        app.buttons["tile-Headache"].tap()
        XCTAssertTrue(app.buttons["field-\(n.pills)"].waitForExistence(timeout: 5))
        shoot(app, "editor-handles")
    }

    // MARK: - Deleting a detail that has entries

    func testDeletingADetailWithEntriesAsksThenErasesOnlyThatDetail() {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemoStats", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = .light
        app.launch()

        // The statistics page is open once, so its loaded snapshot holds the field about to go.
        let tile = app.buttons["tile-Takeout"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.press(forDuration: 1.0)
        let allStats = app.buttons["detail-all-stats"]
        XCTAssertTrue(allStats.waitForExistence(timeout: 5))
        allStats.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats-field-Price"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["detail-menu"].tap()
        app.buttons["detail-edit"].tap()
        XCTAssertTrue(app.buttons["field-Price"].waitForExistence(timeout: 5))
        shoot(app, "delete-with-entries-list")

        // The row's minus (at its leading edge), then the row's Delete.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove, Price'")).firstMatch
        XCTAssertTrue(row.exists)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 48, dy: row.frame.midY)).tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch
        if !confirm.waitForExistence(timeout: 5) { shoot(app, "delete-after-minus") }
        XCTAssertTrue(confirm.exists)
        confirm.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "a detail with entries asks first")
        shoot(app, "delete-with-entries-alert")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'entries'")).firstMatch.exists)
        alert.buttons["Delete"].tap()
        XCTAssertFalse(app.buttons["field-Price"].exists)
        app.buttons["editor-done"].tap()

        // Back on the detail page and the statistics: no crash, Price is gone, the rest is there.
        XCTAssertTrue(allStats.waitForExistence(timeout: 5))
        allStats.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats-field-Restaurant"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["stats-field-Price"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["stats-totals"].exists)
    }
}
