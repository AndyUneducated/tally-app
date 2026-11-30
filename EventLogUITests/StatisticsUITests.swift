import XCTest

/// Project detail → All statistics, on the six-month demo project (`-seedDemoStats`).
@MainActor
final class StatisticsUITests: XCTestCase {
    private func launch(chinese: Bool = false, dark: Bool = false, largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-seedDemoStats", "-trayTimeScale", "30"]
        app.launchArguments += chinese ? ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
                                       : ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app.launch()
        return app
    }

    private func openDetail(_ app: XCUIApplication, chinese: Bool = false) {
        let tile = app.buttons["tile-\(chinese ? "外卖" : "Takeout")"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["detail-menu"].waitForExistence(timeout: 5))
    }

    /// Swipes until the element is on screen (the list and the page load lazily).
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 8) {
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeUp() }
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeDown() }
    }

    func testDetailOpensAllStatistics() {
        let app = launch()
        openDetail(app)
        XCTAssertTrue(app.descendants(matching: .any)["detail-summary"].waitForExistence(timeout: 5))
        let link = app.buttons["detail-all-stats"]
        reveal(link, in: app)
        link.tap()
        XCTAssertTrue(app.navigationBars["All statistics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["stats-totals"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["stats-intervals"].exists)
    }

    // MARK: Screenshots (set TEST_RUNNER_SCREENSHOTS=1; folder `screens-0.3`)

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let png = app.screenshot().pngRepresentation
        Screenshots.write(png, named: name, folder: "screens-0.3")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func capture(chinese: Bool, dark: Bool, largestText: Bool) {
        let tag = "\(chinese ? "zh" : "en")-\(dark ? "dark" : "light")" + (largestText ? "-axxxl" : "")
        let app = launch(chinese: chinese, dark: dark, largestText: largestText)
        openDetail(app, chinese: chinese)
        sleep(1)
        shoot(app, "1-detail-\(tag)")
        app.swipeUp()
        sleep(1)
        shoot(app, "2-detail-scrolled-\(tag)")
        app.swipeDown(); app.swipeDown()
        let link = app.buttons["detail-all-stats"]
        reveal(link, in: app)
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats-totals"].waitForExistence(timeout: 10))
        sleep(1)
        shoot(app, "3-stats-top-\(tag)")
        let heatmap = app.descendants(matching: .any)["stats-heatmap"]
        let pages = largestText ? 16 : 9
        for page in 0..<pages {
            app.swipeUp(velocity: .slow)
            if page == 0 && !largestText && heatmap.exists && heatmap.isHittable {
                heatmap.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()   // a recent day
            }
            sleep(1)
            shoot(app, "4-stats-\(String(format: "%02d", page + 1))-\(tag)")
        }
        // The trend by week.
        for _ in 0..<pages + 2 { app.swipeDown(velocity: .fast) }
        let week = app.buttons[chinese ? "按周" : "Week"]
        reveal(week, in: app, swipes: 3)
        if week.exists { week.tap(); sleep(1); shoot(app, "5-stats-trend-week-\(tag)") }
    }

    func testScreensEnLight() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: false) }
    func testScreensEnDark() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: true, largestText: false) }
    func testScreensZhDark() throws { try Screenshots.requireEnabled(); capture(chinese: true, dark: true, largestText: false) }
    func testScreensLargestTextEn() throws { try Screenshots.requireEnabled(); capture(chinese: false, dark: false, largestText: true) }
}
