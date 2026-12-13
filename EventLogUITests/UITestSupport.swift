import XCTest

extension XCUIElement {
    /// Waits until the element exists and can be tapped, then taps it. Use it for the first tap
    /// after launch: right after `launch()` an element can exist before the app accepts touches.
    func tapWhenHittable(timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        let ready = NSPredicate(format: "exists == true AND hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: self)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(self) never became hittable", file: file, line: line)
        tap()
    }
}

extension XCUIApplication {
    /// Swipes a project's tile left and taps the "Edit" button it shows: the project editor.
    func openEditor(of project: String, file: StaticString = #filePath, line: UInt = #line) {
        let tile = buttons["tile-\(project)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15), "no tile for \(project)", file: file, line: line)
        let edit = buttons["tile-edit-\(project)"]
        for _ in 0..<3 where !(edit.exists && edit.isHittable) {
            tile.swipeLeft()
            _ = edit.waitForExistence(timeout: 2)
        }
        // The strip slides in: tap it once it is fully out, or the tap can land on the tile (a log).
        for _ in 0..<30 where edit.frame.width < 60 { usleep(100_000) }
        usleep(300_000)
        edit.tap()
        XCTAssertTrue(textFields["editor-name"].waitForExistence(timeout: 5), "the editor opened", file: file, line: line)
    }

    /// A project's page (history and statistics): its editor, then "History & statistics".
    func openDetail(of project: String, file: StaticString = #filePath, line: UInt = #line) {
        openEditor(of: project, file: file, line: line)
        buttons["editor-details"].tap()
        XCTAssertTrue(buttons["detail-menu"].waitForExistence(timeout: 5), "the detail page opened", file: file, line: line)
    }
}

extension XCUIElement {
    /// The project name of a tile ("tile-Name").
    var tileProject: String { String(identifier.dropFirst("tile-".count)) }
}
