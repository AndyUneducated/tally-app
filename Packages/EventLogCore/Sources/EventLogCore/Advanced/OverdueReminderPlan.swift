import Foundation

/// A project as the reminder planner reads it: plain values, copied on the main actor.
public struct ReminderCandidate: Sendable {
    public var id: UUID
    public var name: String
    public var isArchived: Bool
    public var predictsNext: Bool
    public var remindsWhenOverdue: Bool
    public var days: [LocalDay]

    public init(id: UUID, name: String, isArchived: Bool, predictsNext: Bool, remindsWhenOverdue: Bool, days: [LocalDay]) {
        self.id = id
        self.name = name
        self.isArchived = isArchived
        self.predictsNext = predictsNext
        self.remindsWhenOverdue = remindsWhenOverdue
        self.days = days
    }
}

/// One local notification: "It's been about `days` days since `projectName`."
public struct OverdueReminder: Equatable, Sendable {
    public var projectID: UUID
    public var projectName: String
    /// The usual gap; at `fireDate` it is exactly that long since the last entry.
    public var days: Int
    public var fireDate: Date
    public var identifier: String { OverdueReminderPlan.identifierPrefix + projectID.uuidString }
}

/// Which overdue reminders should be pending. The app replaces every pending reminder with this
/// plan whenever entries, projects or the switches change, so a deleted, archived or switched-off
/// project simply drops out.
public enum OverdueReminderPlan {
    public static let identifierPrefix = "overdue-"

    /// One reminder per active project that predicts and reminds (with the global switch on) and
    /// has an estimate, at 9:00 local on its predicted day. A predicted morning that has already
    /// passed gets none: the reminder fires once, when the gap is reached, and is not repeated.
    /// Ordered by fire date.
    public static func plan(
        _ candidates: [ReminderCandidate], features: AdvancedFeatures, now: Date, calendar: Calendar = .current
    ) -> [OverdueReminder] {
        candidates.compactMap { c -> OverdueReminder? in
            guard !c.isArchived, features.remindsWhenOverdue(predictsNext: c.predictsNext, reminds: c.remindsWhenOverdue),
                  case .estimate(let e) = IntervalPrediction.make(days: c.days),
                  let fire = IntervalPrediction.reminderDate(on: e.nextDay, calendar: calendar), fire > now
            else { return nil }
            return OverdueReminder(projectID: c.id, projectName: c.name, days: e.usualDays, fireDate: fire)
        }
        .sorted { ($0.fireDate, $0.projectName) < ($1.fireDate, $1.projectName) }
    }
}
