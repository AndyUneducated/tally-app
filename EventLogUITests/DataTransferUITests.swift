import XCTest

/// Export from Settings reaches the system share sheet. (Import goes through the system file
/// picker, which UI tests cannot drive reliably; Core and hosted tests cover it.)
@MainActor
final class DataTransferUITests: XCTestCase {
    func testExportAllDataOpensTheShareSheet() {
        let app = XCUIApplication()
        app.launchArguments += ["-inMemoryStore", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        app.buttons["settings"].tapWhenHittable()
        let export = app.buttons["settings-export"]
        XCTAssertTrue(export.waitForExistence(timeout: 5))
        export.tap()

        let shareSheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(shareSheet.waitForExistence(timeout: 10), app.debugDescription)
    }
}
