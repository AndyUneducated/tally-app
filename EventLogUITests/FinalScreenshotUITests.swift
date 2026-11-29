import XCTest

/// Screenshot-only (set `TEST_RUNNER_SCREENSHOTS=1`; `TEST_RUNNER_SCREENSHOT_DIR` is the folder that
/// gets a `final/` subfolder). Every screen in en light, en dark, zh-Hans dark and zh-Hans light,
/// plus home, detail tray and detail at the largest accessibility text size in en and
/// zh-Hans. Run on its own, not with the suite.
@MainActor
final class FinalScreenshotUITests: XCTestCase {
    private struct Names {
        let headache, severity, severe, medicine, pain, pills, lasted, dizzy, fever, newProject, price, add, cancel, discard: String
        let temperature, water, medium, nap, slept: String
        let thirtyMinutes: String
    }
    private let en = Names(headache: "Headache", severity: "Severity", severe: "Severe", medicine: "Took medicine",
                           pain: "Pain", pills: "Pills", lasted: "Lasted", dizzy: "Dizzy", fever: "Fever",
                           newProject: "Haircut", price: "Price", add: "Add", cancel: "Cancel", discard: "Discard",
                           temperature: "Temperature", water: "Water", medium: "Medium", nap: "Nap", slept: "Slept", thirtyMinutes: "30m")
    private let zh = Names(headache: "头疼", severity: "程度", severe: "重", medicine: "吃药",
                           pain: "疼痛", pills: "药量", lasted: "持续", dizzy: "头晕", fever: "发烧",
                           newProject: "理发", price: "价格", add: "添加", cancel: "取消", discard: "放弃",
                           temperature: "体温", water: "喝水", medium: "中", nap: "小睡", slept: "睡了", thirtyMinutes: "30分")

    private func launch(chinese: Bool, dark: Bool, largestText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        // `-didLongPress NO` brings back the first-run hint the simulator remembers as seen.
        app.launchArguments += ["-inMemoryStore", "-seedDemo", "-seedDemoHistory", "-didLongPress", "NO",
                                "-trayTimeScale", "30"]   // the tray must not vanish mid-capture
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

        // The tray (collapsed), then expanded: untouched (top, lower), then filled (top, lower).
        if largestText { tile.tapWhenHittable() } else { tile.tap() }
        XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "home-tray", tag)
        app.buttons["tray-all"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "entry-unset", tag)
        app.swipeUp()
        shoot(app, "entry-unset-lower", tag)
        if largestText {
            app.swipeUp(); app.swipeUp()
            shoot(app, "entry-unset-bottom", tag)
            app.buttons["tray-done"].tap()
        } else {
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
            app.buttons["tray-done"].tap()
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

    // MARK: Detail tray set (folder `tray`)

    /// Writes a text file next to the tray screenshots.
    private func note(_ text: String, named name: String) {
        let base = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("EventLogScreens")
        let dir = base.appendingPathComponent("tray")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func shootTray(_ app: XCUIApplication, _ name: String, _ tag: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: "\(name)-\(tag)", folder: "tray")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "tray-\(name)-\(tag)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A new project whose only field is an optional one of `type`, made in the project editor.
    private func createProject(_ app: XCUIApplication, name: String, field: String, type: String, add addWord: String) {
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
        app.alerts.buttons[addWord].tap()
        XCTAssertTrue(app.buttons["field-\(field)"].waitForExistence(timeout: 5))
        app.buttons["editor-done"].tap()
        XCTAssertTrue(app.buttons["tile-\(name)"].waitForExistence(timeout: 5))
    }

    private func captureTray(chinese: Bool, dark: Bool, largestText: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" + (largestText ? "-axxxl" : "")
        let n = chinese ? zh : en
        let app = launch(chinese: chinese, dark: dark, largestText: largestText)
        let tile = app.buttons["tile-\(n.headache)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        sleep(1)
        shootTray(app, "1-home", tag)
        let window = app.windows.firstMatch.frame
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'")).allElementsBoundByIndex
        let lines = tiles.map { "\($0.identifier) \($0.frame) hittable=\($0.isHittable)" }
        note("window \(window)\n" + lines.joined(separator: "\n"), named: "tiles-\(tag).txt")

        if largestText {
            tile.tapWhenHittable()
            XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
            sleep(1)
            shootTray(app, "2-collapsed", tag)
            return
        }

        tile.tapWhenHittable()
        XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
        sleep(1)
        shootTray(app, "2-collapsed", tag)
        app.buttons["\(n.severity)-\(n.medium)"].tap()
        sleep(1)
        shootTray(app, "3-collapsed-value", tag)
        app.buttons["tray-all"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
        sleep(1)
        shootTray(app, "5-expanded", tag)
        let temperature = app.textFields["\(n.temperature)-number"]
        temperature.tap()
        temperature.typeText("38.5")
        sleep(1)
        shootTray(app, "6-expanded-typing", tag)
        app.buttons["keyboard-done"].tap()
        app.buttons["tray-done"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForNonExistence(timeout: 5))

        app.buttons["tile-\(n.water)"].tap()
        XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
        sleep(1)
        shootTray(app, "4-strip", tag)

        createProject(app, name: n.nap, field: n.slept, type: "duration", add: n.add)
        app.buttons["tile-\(n.nap)"].tap()
        XCTAssertTrue(app.buttons["\(n.slept)-set"].waitForExistence(timeout: 5))
        app.buttons["\(n.slept)-set"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
        sleep(1)
        shootTray(app, "7-duration-set-expanded", tag)
        app.buttons["tray-done"].tap()
        XCTAssertTrue(app.buttons["tray-done"].waitForNonExistence(timeout: 5))

        createProject(app, name: n.newProject, field: n.price, type: "number", add: n.add)
        app.buttons["tile-\(n.newProject)"].tap()
        let price = app.textFields["\(n.price)-number"]
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        price.tap()
        price.typeText("25")
        sleep(2)
        shootTray(app, "8-collapsed-typing", tag)
    }

    func testTrayEnLight() throws { try Screenshots.requireEnabled(); captureTray(chinese: false, dark: false, largestText: false) }
    func testTrayEnDark() throws { try Screenshots.requireEnabled(); captureTray(chinese: false, dark: true, largestText: false) }
    func testTrayZhDark() throws { try Screenshots.requireEnabled(); captureTray(chinese: true, dark: true, largestText: false) }
    func testTrayZhLight() throws { try Screenshots.requireEnabled(); captureTray(chinese: true, dark: false, largestText: false) }
    func testTrayLargestTextEn() throws { try Screenshots.requireEnabled(); captureTray(chinese: false, dark: false, largestText: true) }
    func testTrayLargestTextZh() throws { try Screenshots.requireEnabled(); captureTray(chinese: true, dark: true, largestText: true) }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true, largestText: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: false) }
    func testScreensZhLight() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: false, largestText: false) }
    func testScreensLargestTextEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: true) }
    func testScreensLargestTextZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: true) }
}
