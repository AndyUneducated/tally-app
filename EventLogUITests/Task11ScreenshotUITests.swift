import XCTest

/// Screenshot-only (set `TEST_RUNNER_SCREENSHOTS=1`; add `TEST_RUNNER_SCREENSHOT_DIR` for the output
/// folder). Every main page in light/dark x en/zh-Hans, plus home, entry sheet and detail at the
/// largest accessibility text size. Run on its own, not with the suite.
@MainActor
final class Task11ScreenshotUITests: XCTestCase {
    private struct Names {
        let headache, severity, mild, severe, medicine, pain, pills, lasted, temperature, dizzy, fever: String
    }
    private let en = Names(headache: "Headache", severity: "Severity", mild: "Mild", severe: "Severe", medicine: "Took medicine",
                           pain: "Pain", pills: "Pills", lasted: "Lasted", temperature: "Temperature", dizzy: "Dizzy", fever: "Fever")
    private let zh = Names(headache: "头疼", severity: "程度", mild: "轻", severe: "重", medicine: "吃药",
                           pain: "疼痛", pills: "药量", lasted: "持续", temperature: "体温", dizzy: "头晕", fever: "发烧")

    private func launch(chinese: Bool, dark: Bool, largestText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo", "-seedDemoHistory"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "task-11")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openEntrySheet(_ app: XCUIApplication, _ n: Names) {
        app.buttons["tile-\(n.headache)"].tapWhenHittable()
        XCTAssertTrue(app.buttons["toast-details"].waitForExistence(timeout: 5))
        app.buttons["toast-details"].tap()
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
    }

    private func capture(chinese: Bool, dark: Bool, largestText: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" + (largestText ? "-axxxl" : "")
        let n = chinese ? zh : en
        let app = launch(chinese: chinese, dark: dark, largestText: largestText)
        let tile = app.buttons["tile-\(n.headache)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        sleep(1)
        shoot(app, "home-\(tag)")   // never logged, 3 days ago, 1 day ago

        // Entry sheet, untouched, then top and lower part.
        openEntrySheet(app, n)
        shoot(app, "entry-unset-\(tag)")
        app.swipeUp()
        shoot(app, "entry-unset-lower-\(tag)")
        if largestText {
            app.swipeUp(); app.swipeUp()
            shoot(app, "entry-unset-bottom-\(tag)")
        } else {
            // Fill some fields (tapping scrolls the control into view).
            app.buttons["\(n.severity)-\(n.severe)"].tap()
            app.buttons["\(n.medicine)-yes"].tap()
            app.buttons["\(n.pain)-7"].tap()
            sleep(1)
            shoot(app, "entry-set-\(tag)")
            app.buttons["\(n.pills)-plus"].tap()
            app.buttons["\(n.pills)-plus"].tap()
        }
        // Duration: tapping Set reveals the wheels (nothing written), then a wheel moves.
        app.buttons["\(n.lasted)-set"].tap()
        sleep(1)
        shoot(app, "entry-duration-revealed-\(tag)")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: chinese ? "30分" : "30m")
        sleep(1)
        shoot(app, "entry-set-lower-\(tag)")
        app.buttons["entry-done"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        // Toast: a fresh one-tap entry.
        tile.tap()
        XCTAssertTrue(app.buttons["toast-undo"].waitForExistence(timeout: 5))
        shoot(app, "home-toast-\(tag)")

        if !largestText {
            // Required-fields sheets: a level, and a number (placeholder).
            app.buttons["tile-\(n.dizzy)"].tap()
            XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
            shoot(app, "required-\(tag)")
            app.buttons["required-cancel"].tap()
            XCTAssertTrue(app.buttons["tile-\(n.fever)"].waitForExistence(timeout: 5))
            app.buttons["tile-\(n.fever)"].tap()
            XCTAssertTrue(app.buttons["required-cancel"].waitForExistence(timeout: 5))
            shoot(app, "required-number-\(tag)")
            app.buttons["required-cancel"].tap()

            // Project editor (top, bottom) and a field editor.
            XCTAssertTrue(app.buttons["edit-toggle"].waitForExistence(timeout: 5))
            app.buttons["edit-toggle"].tap()
            tile.tap()
            XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
            shoot(app, "editor-top-\(tag)")
            for _ in 0..<4 { app.swipeUp(velocity: .fast) }
            shoot(app, "editor-bottom-\(tag)")
            let row = app.descendants(matching: .any)["field-\(n.severity)"].firstMatch
            for _ in 0..<8 where !row.isHittable { app.swipeDown(velocity: .fast) }
            row.tap()
            XCTAssertTrue(app.descendants(matching: .any)["field-required"].waitForExistence(timeout: 5))
            shoot(app, "field-editor-\(tag)")
            app.navigationBars.buttons.firstMatch.tap()
            app.buttons["editor-cancel"].tap()
            app.buttons["edit-toggle"].tap()
        }

        // Detail, its menu, then (default size) archive a project and show Settings.
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        shoot(app, "detail-\(tag)")
        if largestText { return }
        app.buttons["detail-menu"].tap()
        sleep(1)
        shoot(app, "detail-menu-\(tag)")
        app.buttons["detail-archive"].tap()
        let archive = app.alerts.buttons.element(boundBy: 1)
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        shoot(app, "archive-alert-\(tag)")
        app.alerts.buttons.matching(NSPredicate(format: "label != %@ AND label != %@", "Cancel", "取消")).firstMatch.tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        sleep(1)
        shoot(app, "settings-\(tag)")
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true, largestText: false) }
    func testScreensZhLight() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: false, largestText: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: false) }
    func testScreensLargestTextEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: true) }
    func testScreensLargestTextZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: true) }
    func testScreensLargestTextEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true, largestText: true) }
}
