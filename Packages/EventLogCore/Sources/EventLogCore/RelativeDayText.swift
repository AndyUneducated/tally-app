import Foundation

/// How long ago a project was last logged, ready for the UI to turn into words.
public enum RelativeDay: Equatable, Sendable {
    case never
    case today(count: Int)
    case daysAgo(Int)

    public init(summary: ProjectSummary) {
        if summary.todayCount > 0 {
            self = .today(count: summary.todayCount)
        } else if let days = summary.daysSinceLast {
            self = .daysAgo(days)
        } else {
            self = .never
        }
    }
}
