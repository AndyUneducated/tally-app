import Foundation

public struct ProjectSummary: Equatable, Sendable {
    public let lastDay: LocalDay?
    /// 0 when logged today.
    public let daysSinceLast: Int?
    public let todayCount: Int
    /// Seven flags, from six days ago to today.
    public let lastSevenDays: [Bool]

    @MainActor
    public init(project: Project, today: LocalDay) {
        let days = (project.entries ?? []).map(\.day)
        let daySet = Set(days)
        lastDay = days.max()
        daysSinceLast = lastDay.map { $0.days(until: today) }
        todayCount = days.filter { $0 == today }.count
        lastSevenDays = (-6...0).map { daySet.contains(today.adding(days: $0)) }
    }
}
