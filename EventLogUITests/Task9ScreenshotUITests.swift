import XCTest

/// Screenshot-only: home, entry sheet, project editor and project detail in light/dark x en/zh,
/// plus home and detail at the largest accessibility text size. Run on its own, not with the suite.
@MainActor
final class Task9ScreenshotUITests: XCTestCase {
    private func launch(chinese: Bool, dark: Bool, largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "task-9")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private struct Names {
        let headache, severity, mild, medium, severe, triggers, stress, medicine: String
    }
    private let en = Names(headache: "Headache", severity: "Severity", mild: "Mild", medium: "Medium", severe: "Severe", triggers: "Triggers", stress: "Stress", medicine: "Took medicine")
    private let zh = Names(headache: "头疼", severity: "程度", mild: "轻", medium: "中", severe: "重", triggers: "诱因", stress: "压力", medicine: "吃药")

    /// Logs the headache project and fills the new entry; leaves the home screen showing.
    private func logFilled(_ app: XCUIApplication, _ n: Names, level: String, medicine: Bool, trigger: String?) {
        app.buttons["tile-\(n.headache)"].tap()
        app.buttons["toast-details"].tap()
        XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
        app.buttons["\(n.severity)-\(level)"].tap()
        if medicine { app.buttons["\(n.medicine)-yes"].tap() }
        if let trigger { app.buttons["\(n.triggers)-\(trigger)"].tap() }
        app.buttons["entry-done"].tap()
    }

    private func capture(chinese: Bool, dark: Bool, largestText: Bool = false) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" + (largestText ? "-axxxl" : "")
        let n = chinese ? zh : en
        let app = launch(chinese: chinese, dark: dark, largestText: largestText)
        let tile = app.buttons["tile-\(n.headache)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        if !largestText {
            // Entry sheet (top of it).
            tile.tap()
            app.buttons["toast-details"].tap()
            XCTAssertTrue(app.buttons["entry-done"].waitForExistence(timeout: 5))
            shoot(app, "entry-\(tag)")
            app.buttons["entry-done"].tap()
        }

        // History: two filled entries, then a third one-tap entry; the home screen shows its toast.
        if !largestText {
            logFilled(app, n, level: n.mild, medicine: false, trigger: nil)
            logFilled(app, n, level: n.severe, medicine: true, trigger: n.stress)
        }
        tile.tap()
        XCTAssertTrue(app.buttons["toast-undo"].waitForExistence(timeout: 5))
        shoot(app, "home-\(tag)")

        if !largestText {
            // Project editor, opened from the home grid's edit mode.
            app.buttons["edit-toggle"].tap()
            tile.tap()
            XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
            shoot(app, "editor-\(tag)")
            app.buttons["editor-cancel"].tap()
            app.buttons["edit-toggle"].tap()
        }

        // Detail.
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
        shoot(app, "detail-\(tag)")
        if !largestText {
            app.buttons["detail-menu"].tap()
            shoot(app, "detail-menu-\(tag)")
        }
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true) }
    func testScreensZhLight() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true) }
    func testScreensLargestTextEn() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: true) }
    func testScreensLargestTextZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: true) }

    /// The project editor scrolled to the bottom (color row, icon grid) and the editor of a field
    /// that already has data (locked type row), dark zh-Hans.
    func testEditorBottomAndLockedFieldZhDark() throws {
        try Screenshots.requireEnabled()
        let n = zh
        let app = launch(chinese: true, dark: true)
        XCTAssertTrue(app.buttons["tile-\(n.headache)"].waitForExistence(timeout: 5))
        logFilled(app, n, level: n.medium, medicine: true, trigger: n.stress)
        app.buttons["edit-toggle"].tap()
        app.buttons["tile-\(n.headache)"].tap()
        XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        shoot(app, "editor-bottom-zh-dark")
        let row = app.descendants(matching: .any)["field-\(n.severity)"].firstMatch
        for _ in 0..<8 where !row.isHittable { app.swipeDown(velocity: .fast) }
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["field-type-locked"].waitForExistence(timeout: 5))
        shoot(app, "field-locked-type-zh-dark")
    }
}
