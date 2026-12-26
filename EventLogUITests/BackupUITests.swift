import XCTest

/// Going back to a backup from Settings, and the screen for a store that does not open.
@MainActor
final class BackupUITests: XCTestCase {
    private func launch(_ extra: [String], chinese: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += extra + ["-seedDemo", "-AppleLanguages", chinese ? "(zh-Hans)" : "(en)", "-AppleLocale", chinese ? "zh_CN" : "en_US"]
        app.launch()
        return app
    }

    private func firstTile(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-' AND identifier != 'tile-new'")).firstMatch
    }

    func testRestoringABackupBringsADeletedProjectBack() {
        for chinese in [false, true] {
            let app = launch(["-temporaryStore"], chinese: chinese)
            let tile = firstTile(app)
            XCTAssertTrue(tile.waitForExistence(timeout: 15))
            let name = tile.tileProject
            app.openDetail(of: name)
            app.buttons["detail-menu"].tap()
            app.buttons[chinese ? "删除项目" : "Delete project"].tapWhenHittable()
            app.alerts.buttons[chinese ? "删除" : "Delete"].tapWhenHittable()
            XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["tile-\(name)"].waitForNonExistence(timeout: 5))

            app.buttons["settings"].tapWhenHittable()
            app.buttons["settings-backups"].tapWhenHittable()
            let backup = app.buttons["backup-delete"]
            XCTAssertTrue(backup.waitForExistence(timeout: 5))
            Screenshots.write(app.screenshot().pngRepresentation, named: chinese ? "backups-zh" : "backups-en", folder: "backup")
            backup.tap()
            app.alerts.buttons[chinese ? "恢复" : "Restore"].tapWhenHittable()
            XCTAssertTrue(app.alerts.buttons.firstMatch.waitForExistence(timeout: 15))
            Screenshots.write(app.screenshot().pngRepresentation, named: chinese ? "restored-zh" : "restored-en", folder: "backup")
            app.alerts.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["tile-\(name)"].waitForExistence(timeout: 10), "the project is back on the grid")
        }
    }

    func testADamagedStoreIsRescuedFromItsBackup() {
        for chinese in [false, true] {
            let app = launch(["-damagedStore"], chinese: chinese)
            XCTAssertTrue(app.staticTexts["store-error"].waitForExistence(timeout: 15))
            Screenshots.write(app.screenshot().pngRepresentation, named: chinese ? "rescue-zh" : "rescue-en", folder: "backup")
            app.buttons["store-retry"].tap()
            XCTAssertTrue(app.staticTexts["store-error"].exists, "still damaged")
            app.buttons["store-restore"].tapWhenHittable()
            app.alerts.buttons[chinese ? "恢复" : "Restore"].tapWhenHittable()
            XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 10) || app.alerts.buttons["好"].exists)
            app.alerts.buttons.firstMatch.tap()
            XCTAssertTrue(firstTile(app).waitForExistence(timeout: 10))
        }
    }
}
