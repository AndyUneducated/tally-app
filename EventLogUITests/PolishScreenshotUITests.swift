import XCTest

/// 0.6 screens to look at (set `TEST_RUNNER_SCREENSHOTS=1`; folder `screens-0.6` under
/// `TEST_RUNNER_SCREENSHOT_DIR`): the collapsed tray at the default and the largest text size,
/// and the import sheets opened from bundled DEBUG samples (`-debugImportSample`).
@MainActor
final class PolishScreenshotUITests: XCTestCase {
    private func launch(chinese: Bool, dark: Bool, largestText: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemo", "-seedDemoHistory", "-trayTimeScale", "30"] + extra
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
            : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        sleep(1)
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "screens-0.6")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static let variants: [(chinese: Bool, dark: Bool)] = [(false, false), (false, true), (true, true)]
    private func tag(_ chinese: Bool, _ dark: Bool) -> String { "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" }

    /// Item 8: the collapsed tray at the default size (no empty band under "All n details").
    func testTrayDefaultSize() throws {
        try Screenshots.requireEnabled()
        for v in Self.variants {
            let app = launch(chinese: v.chinese, dark: v.dark)
            app.buttons["tile-\(v.chinese ? "头疼" : "Headache")"].tapWhenHittable()
            XCTAssertTrue(app.buttons["tray-all"].waitForExistence(timeout: 5))
            shoot(app, "8-tray-collapsed-\(tag(v.chinese, v.dark))")
            app.buttons["tile-\(v.chinese ? "喝水" : "Water")"].tap()
            XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
            shoot(app, "8-tray-strip-\(tag(v.chinese, v.dark))")
            app.terminate()
        }
    }

    /// Item 7: the tray title at the largest accessibility size, collapsed and expanded.
    func testTrayLargestText() throws {
        try Screenshots.requireEnabled()
        for chinese in [false, true] {
            let app = launch(chinese: chinese, dark: false, largestText: true)
            app.buttons["tile-\(chinese ? "头疼" : "Headache")"].tapWhenHittable()
            XCTAssertTrue(app.buttons["tray-undo"].waitForExistence(timeout: 5))
            shoot(app, "7-tray-axxxl-\(chinese ? "zh" : "en")")
            app.buttons["tray-all"].tapWhenHittable()
            XCTAssertTrue(app.buttons["tray-done"].waitForExistence(timeout: 5))
            shoot(app, "7-tray-axxxl-expanded-\(chinese ? "zh" : "en")")
            app.terminate()
        }
    }

    /// Item 11: the Since import summary and the CSV mapping sheet, from the bundled samples.
    private func captureImportSheets(chinese: Bool, dark: Bool) {
        for sample in ["since", "csv"] {
            let app = launch(chinese: chinese, dark: dark, extra: ["-debugImportSample", sample])
            app.buttons["settings"].tapWhenHittable()
            XCTAssertTrue(app.buttons["import-confirm"].waitForExistence(timeout: 10), "the \(sample) sheet")
            shoot(app, "11-import-\(sample)-\(tag(chinese, dark))")
            if sample == "csv" {
                app.swipeUp(); app.swipeUp()
                shoot(app, "11-import-csv-lower-\(tag(chinese, dark))")
            }
            app.terminate()
        }
    }

    func testImportSheetsEnLight() throws { try Screenshots.requireEnabled(); captureImportSheets(chinese: false, dark: false) }
    func testImportSheetsEnDark() throws { try Screenshots.requireEnabled(); captureImportSheets(chinese: false, dark: true) }
    func testImportSheetsZhDark() throws { try Screenshots.requireEnabled(); captureImportSheets(chinese: true, dark: true) }
}
