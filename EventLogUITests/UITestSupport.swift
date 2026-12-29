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
    /// A project's page (history and statistics): swipes its tile left and taps the "Details"
    /// button that shows. Does nothing when that page is already open.
    func openDetail(of project: String, file: StaticString = #filePath, line: UInt = #line) {
        if buttons["detail-menu"].exists, navigationBars[project].exists { return }
        let tile = buttons["tile-\(project)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15), "no tile for \(project)", file: file, line: line)
        let details = buttons["tile-detail-\(project)"]
        for _ in 0..<3 where !(details.exists && details.isHittable) {
            tile.swipeLeftPartway()
            _ = details.waitForExistence(timeout: 2)
        }
        // The strip slides in: tap it once it is fully out, or the tap can land on the tile (a log).
        for _ in 0..<30 where details.frame.width < 60 { usleep(100_000) }
        usleep(300_000)
        details.tap()
        XCTAssertTrue(buttons["detail-menu"].waitForExistence(timeout: 5), "the detail page opened", file: file, line: line)
    }

    /// The project editor: the project's page, then "Edit project" in its menu. Closing the
    /// editor leaves the project's page open.
    func openEditor(of project: String, file: StaticString = #filePath, line: UInt = #line) {
        openDetail(of: project, file: file, line: line)
        buttons["detail-menu"].tap()
        let edit = buttons["detail-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "the menu has Edit project", file: file, line: line)
        edit.tap()
        XCTAssertTrue(textFields["editor-name"].waitForExistence(timeout: 5), "the editor opened", file: file, line: line)
    }

    /// From a project's page back to the home grid.
    func backToHome(file: StaticString = #filePath, line: UInt = #line) {
        navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(buttons["tile-new"].waitForExistence(timeout: 5), "back on the home grid", file: file, line: line)
    }
}

extension XCUIElement {
    /// A short swipe left over a tile, far enough to leave its "Details" button showing but not
    /// a full swipe (`swipeLeft()` is one: it opens the details at once).
    func swipeLeftPartway() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// The same to the right: leaves the tile's "Log past" button showing.
    func swipeRightPartway() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// The project name of a tile ("tile-Name").
    var tileProject: String { String(identifier.dropFirst("tile-".count)) }
}
