import Foundation

public struct ProjectSummary: Equatable, Sendable {
    /// Never after `today`: see `init`.
    public let lastDay: LocalDay?
    /// 0 when logged today; never negative.
    public let daysSinceLast: Int?
    public let todayCount: Int
    /// Seven flags, from six days ago to today.
    public let lastSevenDays: [Bool]

    /// An entry whose day is after `today` (logged, then the device travelled west across a date
    /// line or time zone) counts as today everywhere, so the status never reads "-1 days ago".
    @MainActor
    public init(project: Project, today: LocalDay) {
        let days = (project.entries ?? []).map { min($0.day, today) }
        let daySet = Set(days)
        lastDay = days.max()
        daysSinceLast = lastDay.map { $0.days(until: today) }
        todayCount = days.filter { $0 == today }.count
        lastSevenDays = (-6...0).map { daySet.contains(today.adding(days: $0)) }
    }
}
