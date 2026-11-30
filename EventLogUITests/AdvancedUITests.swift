import XCTest

/// Advanced features (spec 7.2): hidden until switched on in Settings; with `-seedAdvanced` the
/// switches are on and "Coffee" / "Poor sleep" are related.
@MainActor
final class AdvancedUITests: XCTestCase {
    private func launch(chinese: Bool = false, dark: Bool = false, advanced: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-trayTimeScale", "30"]
        app.launchArguments += advanced ? ["-seedDemoStats", "-seedAdvanced"] : ["-seedDemo"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
                                       : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Swipes until the element is on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) {
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeUp() }
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeDown() }
    }

    private func openDetail(_ app: XCUIApplication, _ name: String) {
        let tile = app.buttons["tile-\(name)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
    }

    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func testAdvancedIsHiddenUntilSwitchedOn() {
        let app = launch(advanced: false)
        // A project that tracks time in the store, but Precise time is off: no time, no prediction.
        openDetail(app, "Headache")
        XCTAssertFalse(element(app, "detail-prediction").exists)
        app.buttons["detail-menu"].tap()
        app.buttons["detail-edit"].tap()
        XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(element(app, "editor-track-time").exists)
        XCTAssertFalse(element(app, "editor-predict").exists)
        app.buttons["editor-cancel"].tap()
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["settings"].tapWhenHittable()
        let related = element(app, "advanced-related")
        reveal(related, in: app)
        XCTAssertTrue(related.exists)
        XCTAssertEqual(related.value as? String, "0")
        XCTAssertFalse(element(app, "advanced-related-page").exists)
        flip(related)
        let page = app.buttons["advanced-related-page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        page.tap()
        XCTAssertTrue(element(app, "related-note").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "related-empty").waitForExistence(timeout: 10), "the demo projects have no history")
    }

    func testSeededRelatedProjectsAndPrediction() {
        let app = launch(advanced: true)
        openDetail(app, "Coffee")
        XCTAssertTrue(element(app, "detail-prediction").waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settings"].tapWhenHittable()
        let page = app.buttons["advanced-related-page"]
        reveal(page, in: app)
        page.tap()
        let row = app.buttons["related-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Coffee") && row.label.contains("Poor sleep"), row.label)
        row.tap()
        XCTAssertTrue(element(app, "related-pair-note").waitForExistence(timeout: 5))
    }

    // MARK: Screenshots (TEST_RUNNER_SCREENSHOTS=1; folder `screens-0.5`)

    private func shoot(_ app: XCUIApplication, _ name: String) {
        sleep(1)
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "screens-0.5")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func capture(chinese: Bool, dark: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")"
        let coffee = chinese ? "咖啡" : "Coffee"
        let app = launch(chinese: chinese, dark: dark, advanced: true)

        // Settings with the Advanced section, then Related projects and one explanation.
        app.buttons["settings"].tapWhenHittable()
        let page = app.buttons["advanced-related-page"]
        reveal(page, in: app)
        shoot(app, "1-settings-advanced-\(tag)")
        page.tap()
        XCTAssertTrue(app.buttons["related-row"].firstMatch.waitForExistence(timeout: 10))
        shoot(app, "2-related-\(tag)")
        app.buttons[chinese ? "7 天" : "7 days"].firstMatch.tap()
        shoot(app, "2b-related-7days-\(tag)")
        app.buttons["related-row"].firstMatch.tap()
        XCTAssertTrue(element(app, "related-pair-note").waitForExistence(timeout: 5))
        shoot(app, "3-related-pair-\(tag)")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        // Detail with the prediction card, history rows with times, an entry with its time row.
        openDetail(app, coffee)
        XCTAssertTrue(element(app, "detail-prediction").waitForExistence(timeout: 10))
        shoot(app, "4-detail-prediction-\(tag)")
        let rows = app.buttons.matching(identifier: "history-row")
        reveal(rows.element(boundBy: 2), in: app)
        shoot(app, "5-history-times-\(tag)")
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(element(app, "entry-done").waitForExistence(timeout: 5))
        shoot(app, "6-entry-time-\(tag)")
        app.buttons["entry-done"].tap()
        sleep(1)

        // The editor's More section with the three options.
        for _ in 0..<4 { app.swipeDown() }
        app.buttons["detail-menu"].tap()
        app.buttons["detail-edit"].tap()
        XCTAssertTrue(app.textFields["editor-name"].waitForExistence(timeout: 5))
        let remind = element(app, "editor-remind")
        reveal(remind, in: app, swipes: 8)
        shoot(app, "7-editor-advanced-\(tag)")
        app.buttons["editor-cancel"].tap()
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true) }
}
