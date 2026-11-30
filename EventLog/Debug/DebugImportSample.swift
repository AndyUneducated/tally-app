#if DEBUG
import Foundation

/// The import samples in `EventLog/DebugSamples` (left out of Release builds): a Since export
/// and a CSV table with a few rows that will be skipped.
@MainActor
enum DebugImportSample {
    static var opened = false

    static func url(for name: String?) -> URL? {
        switch name {
        case "since": Bundle.main.url(forResource: "debug-sample-since", withExtension: "zip")
        case "csv": Bundle.main.url(forResource: "debug-sample", withExtension: "csv")
        default: nil
        }
    }
}
#endif
