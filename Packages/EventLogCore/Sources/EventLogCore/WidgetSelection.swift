import Foundation

/// Which projects a widget shows, and when its timeline needs a new entry.
public enum WidgetSelection {
    public static let mediumLimit = 4

    /// The configured project when it is still active, else the first active project.
    @MainActor
    public static func project(preferred: UUID?, among active: [Project]) -> Project? {
        if let preferred, let match = active.first(where: { $0.id == preferred }) { return match }
        return active.first
    }

    /// The configured projects that are still active, in the configured order without repeats, up
    /// to `limit`. When none of them is (nothing configured, or all archived or deleted), the first
    /// `limit` active projects.
    @MainActor
    public static func projects(preferred: [UUID], among active: [Project], limit: Int = mediumLimit) -> [Project] {
        var seen = Set<UUID>()
        let chosen = preferred.compactMap { id in
            active.first { $0.id == id && seen.insert(id).inserted }
        }
        return Array((chosen.isEmpty ? active : chosen).prefix(limit))
    }

    /// The next local midnight after `date`.
    public static func nextMidnight(after date: Date, calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86_400)
        return calendar.startOfDay(for: tomorrow)
    }

    /// The instants a timeline needs an entry for: now, and the next midnight, when "days since"
    /// rolls over.
    public static func timelineDates(now: Date, calendar: Calendar = .current) -> [Date] {
        [now, nextMidnight(after: now, calendar: calendar)]
    }
}
