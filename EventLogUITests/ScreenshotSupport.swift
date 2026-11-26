import XCTest

/// Screenshot-only tests run only when asked: `TEST_RUNNER_SCREENSHOTS=1 xcodebuild test ...`
/// (the runner sees it as `SCREENSHOTS`). PNGs go to `SCREENSHOT_DIR` (set it the same way) or,
/// by default, a folder in the temporary directory.
enum Screenshots {
    static func requireEnabled() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] == "1",
                          "Screenshot test: set TEST_RUNNER_SCREENSHOTS=1 to run it")
    }

    static func write(_ png: Data, named name: String, folder: String) {
        let base = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("EventLogScreens")
        let dir = base.appendingPathComponent(folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }
}
