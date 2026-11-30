import Foundation

/// The usual gap and the next likely day of a project (spec 7.2): the MEDIAN gap between the
/// distinct days with entries (as in 7.1, several entries on one day are one day), from at least
/// `minimumDays` distinct days.
public enum IntervalPrediction: Equatable, Sendable {
    case notEnoughData(distinctDays: Int)
    case estimate(PredictionEstimate)

    public static let minimumDays = 5
    /// Reminders fire at this hour, local time, on the predicted day.
    public static let reminderHour = 9

    /// - Parameter days: in any order, repeats allowed. Days after `today` (an entry moved into
    ///   the future) are left out, as in `RelatedProjects`.
    public static func make(days: [LocalDay], today: LocalDay) -> IntervalPrediction {
        let ordinals = Array(Set(days.map(\.ordinal).filter { $0 <= today.ordinal })).sorted()
        guard ordinals.count >= minimumDays else { return .notEnoughData(distinctDays: ordinals.count) }
        let gaps = zip(ordinals.dropFirst(), ordinals).map { Double($0 - $1) }
        let median = IntervalStatistics.median(gaps)!
        // Half a day rounds up (schoolbook rounding, as everywhere in the statistics).
        let usual = max(1, Int(median.rounded(.toNearestOrAwayFromZero)))
        let last = ordinals.last!
        return .estimate(PredictionEstimate(
            median: median, usualDays: usual, lastDay: LocalDay(ordinal: last), nextDay: LocalDay(ordinal: last + usual)))
    }

    /// `reminderHour`:00 on `day` in `calendar`'s time zone (daylight saving changes happen at
    /// night, so 9:00 always exists).
    public static func reminderDate(on day: LocalDay, calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: reminderHour, minute: 0))
    }
}

public struct PredictionEstimate: Equatable, Sendable {
    /// The median gap in days (may be a half).
    public var median: Double
    /// The median rounded to whole days, at least 1: "usually every ~N days".
    public var usualDays: Int
    public var lastDay: LocalDay
    /// `lastDay` + `usualDays`: "next around …".
    public var nextDay: LocalDay

    public func isOverdue(today: LocalDay) -> Bool { today > nextDay }

    public func daysSinceLast(today: LocalDay) -> Int { today.ordinal - lastDay.ordinal }
}
