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
    /// Whole days from the last entry to `fireDate`'s day: the usual gap, or more when the
    /// predicted morning had already passed.
    public var days: Int
    public var fireDate: Date

    public init(projectID: UUID, projectName: String, days: Int, fireDate: Date) {
        self.projectID = projectID
        self.projectName = projectName
        self.days = days
        self.fireDate = fireDate
    }

    public var identifier: String { OverdueReminderPlan.identifierPrefix + projectID.uuidString }
}

/// Which overdue reminders should be pending. The app replaces every pending reminder with this
/// plan whenever entries, projects or the switches change, so a deleted, archived or switched-off
/// project simply drops out. A log from Siri or the widget re-plans its own project at once.
public enum OverdueReminderPlan {
    public static let identifierPrefix = "overdue-"

    /// One reminder per active project that predicts and reminds (with the global switch on) and
    /// has an estimate (from the days up to today), at 9:00 local on its predicted day. When that
    /// morning has already passed with no entry since, the project is overdue: the reminder moves
    /// to the next 9:00 instead, once (each re-plan asks again, so it never repeats on its own).
    /// Ordered by fire date.
    public static func plan(
        _ candidates: [ReminderCandidate], features: AdvancedFeatures, now: Date, calendar: Calendar = .current
    ) -> [OverdueReminder] {
        let today = LocalDay(date: now, calendar: calendar)
        return candidates.compactMap { c -> OverdueReminder? in
            guard !c.isArchived, features.remindsWhenOverdue(predictsNext: c.predictsNext, reminds: c.remindsWhenOverdue),
                  case .estimate(let e) = IntervalPrediction.make(days: c.days, today: today),
                  let fireDay = fireDay(for: e, today: today, now: now, calendar: calendar),
                  let fire = IntervalPrediction.reminderDate(on: fireDay, calendar: calendar)
            else { return nil }
            return OverdueReminder(projectID: c.id, projectName: c.name, days: fireDay.ordinal - e.lastDay.ordinal,
                                   fireDate: fire)
        }
        .sorted { ($0.fireDate, $0.projectName) < ($1.fireDate, $1.projectName) }
    }

    /// The predicted day, or (that morning gone) today's 9:00 if still ahead, else tomorrow's.
    private static func fireDay(for e: PredictionEstimate, today: LocalDay, now: Date, calendar: Calendar) -> LocalDay? {
        if let planned = IntervalPrediction.reminderDate(on: e.nextDay, calendar: calendar), planned > now { return e.nextDay }
        guard let nine = IntervalPrediction.reminderDate(on: today, calendar: calendar) else { return nil }
        return nine > now ? today : LocalDay(ordinal: today.ordinal + 1)
    }
}
