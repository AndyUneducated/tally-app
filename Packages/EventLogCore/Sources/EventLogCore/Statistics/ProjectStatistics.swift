import Foundation

/// A count of entries in a period that starts on `start` (a week start or the 1st of a month).
public struct CountBucket: Sendable, Equatable, Hashable {
    public var start: LocalDay
    public var count: Int

    public init(start: LocalDay, count: Int) {
        self.start = start
        self.count = count
    }
}

public struct WeekdayCount: Sendable, Equatable, Hashable {
    /// 1 = Sunday … 7 = Saturday.
    public var weekday: Int
    public var count: Int
}

/// Entries per day from `start` (a week start) through `end` (today).
public struct Heatmap: Sendable, Equatable {
    public var start: LocalDay
    public var end: LocalDay
    /// One count per day, `start` first.
    public var counts: [Int]
    public var maxCount: Int

    public func count(on day: LocalDay) -> Int {
        let index = day.ordinal - start.ordinal
        return counts.indices.contains(index) ? counts[index] : 0
    }
}

/// Spec 7.1 basic statistics for one project. Pure: computed from a `StatisticsSnapshot`, with
/// `today` and the week's first day passed in, so it is testable and runs off the main actor.
public struct ProjectStatistics: Sendable, Equatable {
    public static let trendLength = 12
    public static let heatmapWeeks = 26
    /// A numeric series with more distinct days than this is averaged by month.
    static let dailySeriesLimit = 200

    public var totalEntries: Int
    public var firstDay: LocalDay?
    public var lastDay: LocalDay?
    public var thisWeek: Int
    public var thisMonth: Int
    public var thisYear: Int
    /// Entries per week and per month from the first day through today; nil without entries.
    /// The span counts as at least one week (one month), so a short history is not inflated.
    public var perWeek: Double?
    public var perMonth: Double?
    public var intervals: IntervalStatistics
    /// The last 12 weeks and the last 12 months, oldest first, the current one last.
    public var weekly: [CountBucket]
    public var monthly: [CountBucket]
    public var heatmap: Heatmap
    /// Seven counts, starting at the locale's first weekday.
    public var weekdays: [WeekdayCount]
    /// Entries per hour of day (24), only for a project that tracks time; entries without a time
    /// are left out.
    public var hours: [Int]?
    /// Active fields by sort order, then disabled ones.
    public var fields: [FieldStatistics]
    public var comparisons: [GroupComparison]

    public static func compute(_ snapshot: StatisticsSnapshot, today: LocalDay, firstWeekday: Int) -> ProjectStatistics {
        // A day after today (logged, then the clock moved back across a date line) counts as today.
        let days = snapshot.entries.map { min($0.day, today) }
        let ordinals = days.map(\.ordinal)
        let todayOrdinal = today.ordinal
        var perDay: [Int: Int] = [:]
        for o in ordinals { perDay[o, default: 0] += 1 }

        let weekStart = today.startOfWeek(firstWeekday: firstWeekday)
        let monthStart = today.startOfMonth
        let yearStart = LocalDay(year: today.year, month: 1, day: 1)
        func count(from start: LocalDay) -> Int { ordinals.lazy.filter { $0 >= start.ordinal }.count }

        let first = ordinals.min().map(LocalDay.init(ordinal:))
        let last = ordinals.max().map(LocalDay.init(ordinal:))
        var perWeek: Double?, perMonth: Double?
        if let first, !days.isEmpty {
            let span = Double(todayOrdinal - first.ordinal + 1)
            perWeek = Double(days.count) / max(1, span / 7)
            perMonth = Double(days.count) / max(1, span / (365.25 / 12))
        }

        // Weeks: 12 buckets of 7 days ending with the current week.
        let firstWeek = weekStart.ordinal - 7 * (trendLength - 1)
        var weekCounts = [Int](repeating: 0, count: trendLength)
        for o in ordinals where o >= firstWeek { weekCounts[(o - firstWeek) / 7] += 1 }
        let weekly = weekCounts.enumerated().map { CountBucket(start: LocalDay(ordinal: firstWeek + 7 * $0), count: $1) }

        // Months: 12 calendar months ending with the current one.
        let monthIndex = { (d: LocalDay) in d.year * 12 + d.month - 1 }
        let firstMonth = monthIndex(today) - (trendLength - 1)
        var monthCounts = [Int](repeating: 0, count: trendLength)
        for d in days {
            let i = monthIndex(d) - firstMonth
            if i >= 0 { monthCounts[i] += 1 }
        }
        let monthly = monthCounts.enumerated().map { CountBucket(start: monthStart.addingMonths($0 - (trendLength - 1)), count: $1) }

        // Heatmap: whole weeks, the current one last (it ends today).
        let mapStart = weekStart.ordinal - 7 * (heatmapWeeks - 1)
        let cells = (mapStart...todayOrdinal).map { perDay[$0] ?? 0 }
        let heatmap = Heatmap(start: LocalDay(ordinal: mapStart), end: today, counts: cells, maxCount: cells.max() ?? 0)

        var weekdayCounts = [Int](repeating: 0, count: 7)
        for (o, n) in perDay { weekdayCounts[LocalDay(ordinal: o).weekday - 1] += n }
        let weekdays = (0..<7).map { offset -> WeekdayCount in
            let weekday = (firstWeekday - 1 + offset) % 7 + 1
            return WeekdayCount(weekday: weekday, count: weekdayCounts[weekday - 1])
        }

        var hours: [Int]?
        if snapshot.tracksTime {
            var h = [Int](repeating: 0, count: 24)
            for entry in snapshot.entries { if let hour = entry.hour, (0..<24).contains(hour) { h[hour] += 1 } }
            hours = h
        }

        let fields = FieldStatistics.compute(snapshot, today: today)
        return ProjectStatistics(
            totalEntries: days.count, firstDay: first, lastDay: last,
            thisWeek: count(from: weekStart), thisMonth: count(from: monthStart), thisYear: count(from: yearStart),
            perWeek: perWeek, perMonth: perMonth,
            intervals: IntervalStatistics(distinctOrdinals: Set(ordinals).sorted(), today: todayOrdinal),
            weekly: weekly, monthly: monthly, heatmap: heatmap, weekdays: weekdays, hours: hours,
            fields: fields, comparisons: GroupComparison.compute(snapshot, fields: fields.map(\.field)))
    }
}
