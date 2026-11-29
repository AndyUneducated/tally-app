import XCTest

/// Screenshot-only (set `TEST_RUNNER_SCREENSHOTS=1`; `TEST_RUNNER_SCREENSHOT_DIR` is the folder that
/// gets a `final/` subfolder). Every screen in en light, en dark, zh-Hans dark and zh-Hans light,
/// plus home, toast, details sheet and detail at the largest accessibility text size in en and
/// zh-Hans. Run on its own, not with the suite.
@MainActor
final class FinalScreenshotUITests: XCTestCase {
    private struct Names {
        let headache, severity, severe, medicine, pain, pills, lasted, dizzy, fever, newProject, price, add, cancel, discard: String
        let temperature, water: String
        let thirtyMinutes: String
    }
    private let en = Names(headache: "Headache", severity: "Severity", severe: "Severe", medicine: "Took medicine",
                           pain: "Pain", pills: "Pills", lasted: "Lasted", dizzy: "Dizzy", fever: "Fever",
                           newProject: "Haircut", price: "Price", add: "Add", cancel: "Cancel", discard: "Discard",
                           temperature: "Temperature", water: "Water", thirtyMinutes: "30m")
    private let zh = Names(headache: "头疼", severity: "程度", severe: "重", medicine: "吃药",
                           pain: "疼痛", pills: "药量", lasted: "持续", dizzy: "头晕", fever: "发烧",
                           newProject: "理发", price: "价格", add: "添加", cancel: "取消", discard: "放弃",
                           temperature: "体温", water: "喝水", thirtyMinutes: "30分")

    private func launch(chinese: Bool, dark: Bool, largestText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        // `-didLongPress NO` brings back the first-run hint the simulator remembers as seen.
        app.launchArguments += ["-inMemoryStore", "-seedDemo", "-seedDemoHistory", "-didLongPress", "NO"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String, _ tag: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: "\(name)-\(tag)", folder: "final")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "\(name)-\(tag)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func closeKeyboard(_ app: XCUIApplication) {
        guard app.keyboards.count > 0 else { return }
        if app.buttons["keyboard-done"].exists { app.buttons["keyboard-done"].tap() } else { app.typeText("\n") }
        if app.keyboards.count > 0 { app.swipeDown() }
    }

    private func capture(chinese: Bool, dark: Bool, largestText: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" + (largestText ? "-axxxl" : "")
        let n = chinese ? zh : en
        let app = launch(chinese: chinese, dark: dark, largestText: largestText)
        let tile = app.buttons["tile-\(n.headache)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        sleep(1)
        shoot(app, "home", tag)   // never logged, 3 days ago, 1 day ago, the first-run hint

        if !largestText {
            // New-project page: empty, then a name and one number detail. Cancel discards it.
            app.buttons["tile-new"].tapWhenHittable()
            let name = app.textFields["editor-name"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            closeKeyboard(app)
            sleep(1)
            shoot(app, "new-empty", tag)
            name.tap()
            name.typeText(n.newProject)
            closeKeyboard(app)
            app.buttons["add-field"].tap()
            let typeRow = app.buttons["type-number"]
            XCTAssertTrue(typeRow.waitForExistence(timeout: 5))
            typeRow.tap()
            let detailName = app.alerts.textFields.firstMatch
            XCTAssertTrue(detailName.waitForExistence(timeout: 5))
            detailName.typeText(n.price)
            app.alerts.buttons[n.add].tap()
            XCTAssertTrue(app.buttons["field-\(n.price)"].waitForExistence(timeout: 5))
            closeKeyboard(app)
            shoot(app, "new-filled", tag)
            app.buttons["editor-cancel"].tap()
            app.buttons[n.discard].tap()
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
        }

        // Details sheet: untouched (top, lower), then filled (top, lower).
        if largestText { tile.tapWhenHittable() } else { tile.tap() }
        XCTAssertTrue(app.buttons["toast-details"].waitForExistence(timeout: 5))
        shoot(app, "home-toast", tag)
        app.buttons["toast-details"].tap()
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "entry-unset", tag)
        app.swipeUp()
        shoot(app, "entry-unset-lower", tag)
        if largestText {
            app.swipeUp(); app.swipeUp()
            shoot(app, "entry-unset-bottom", tag)
            app.buttons["entry-done"].tap()
        } else {
            app.swipeDown()
            app.buttons["\(n.severity)-\(n.severe)"].tap()
            app.buttons["\(n.medicine)-yes"].tap()
            app.buttons["\(n.pain)-7"].tap()
            sleep(1)
            shoot(app, "entry-set", tag)
            // A number box in use: the keyboard bar carries "±" and Done.
            let temperature = app.textFields["\(n.temperature)-number"]
            temperature.tap()
            temperature.typeText("5")
            app.buttons["keyboard-sign"].tap()
            sleep(1)
            shoot(app, "entry-keyboard", tag)
            app.buttons["keyboard-done"].tap()
            app.buttons["\(n.pills)-plus"].tap()
            app.buttons["\(n.pills)-plus"].tap()
            app.buttons["\(n.lasted)-set"].tap()
            app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: n.thirtyMinutes)
            sleep(1)
            shoot(app, "entry-set-lower", tag)
            app.buttons["entry-done"].tap()
        }
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        if !largestText {
            // Required-fields sheets: a level, and a number (keyboard up on the number).
            app.buttons["tile-\(n.dizzy)"].tap()
            XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
            sleep(1)
            shoot(app, "required", tag)
            app.buttons["required-cancel"].tap()
            XCTAssertTrue(app.buttons["tile-\(n.fever)"].waitForExistence(timeout: 5))
            app.buttons["tile-\(n.fever)"].tap()
            XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
            sleep(1)
            shoot(app, "required-number", tag)
            app.buttons["required-cancel"].tap()

            // Project editor (top, bottom) and a field editor.
            XCTAssertTrue(app.buttons["edit-toggle"].waitForExistence(timeout: 5))
            app.buttons["edit-toggle"].tap()
            sleep(1)
            shoot(app, "home-reorder", tag)
            tile.tap()
            XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
            shoot(app, "editor-top", tag)
            for _ in 0..<4 { app.swipeUp(velocity: .fast) }
            shoot(app, "editor-bottom", tag)
            let row = app.descendants(matching: .any)["field-\(n.severity)"].firstMatch
            for _ in 0..<8 where !row.isHittable { app.swipeDown(velocity: .fast) }
            row.tap()
            XCTAssertTrue(app.descendants(matching: .any)["field-required"].waitForExistence(timeout: 5))
            shoot(app, "field-editor", tag)
            app.swipeUp()
            shoot(app, "field-editor-lower", tag)
            app.navigationBars.buttons.firstMatch.tap()
            app.buttons["editor-cancel"].tap()
            app.buttons["edit-toggle"].tap()
        }

        // Detail page.
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "detail", tag)
        // A history row with no details ("No details").
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tile-\(n.water)"].waitForExistence(timeout: 5))
        app.buttons["tile-\(n.water)"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "detail-no-details", tag)
        if largestText { return }
        app.navigationBars.buttons.firstMatch.tap()
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))

        // Alerts: delete an entry (cancelled), then the menu, archive (confirmed).
        let history = app.buttons.matching(identifier: "history-row").firstMatch
        history.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Delete", "删除")).firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        shoot(app, "alert-delete-entry", tag)
        app.alerts.buttons[n.cancel].tap()

        app.buttons["detail-menu"].tap()
        sleep(1)
        shoot(app, "detail-menu", tag)
        app.buttons["detail-archive"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        shoot(app, "alert-archive", tag)
        app.alerts.buttons.matching(NSPredicate(format: "label != %@", n.cancel)).firstMatch.tap()

        // Settings with the archived project, then its delete confirmation (cancelled).
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["restore-\(n.headache)"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "settings", tag)
        // Swipe the whole row (a short name near the left edge leaves too little room to swipe).
        app.cells.containing(.button, identifier: "restore-\(n.headache)").firstMatch.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Delete", "删除")).firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        shoot(app, "alert-delete-project", tag)
        app.alerts.buttons[n.cancel].tap()
        app.buttons["restore-\(n.headache)"].tap()
        XCTAssertTrue(app.staticTexts["archived-empty"].waitForExistence(timeout: 5))
        shoot(app, "settings-empty", tag)
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true, largestText: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: false) }
    func testScreensZhLight() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: false, largestText: false) }
    func testScreensLargestTextEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: true) }
    func testScreensLargestTextZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: true) }
}
