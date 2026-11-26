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
