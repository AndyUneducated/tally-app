import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["EventLog"].waitForExistence(timeout: 5))
    }
}
