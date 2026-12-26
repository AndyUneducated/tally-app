import Foundation

/// A Gregorian calendar day without a time zone, whatever calendar the device uses. Statistics are
/// based on this, not on instants.
public struct LocalDay: Hashable, Comparable, Codable, Sendable {
    public let year: Int, month: Int, day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day of `date` in `calendar`'s time zone. Only the time zone counts: a device set to the
    /// Buddhist or Japanese calendar gets the same day as any other.
    public init(date: Date, calendar: Calendar = .current) {
        let c = calendar.gregorian.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// `20261126` -> 2026-11-26. Returns nil when the key is not a real calendar day.
    public init?(key: Int) {
        let candidate = LocalDay(year: key / 10000, month: key / 100 % 100, day: key % 100)
        guard candidate.key == key, candidate.utcDate != nil else { return nil }
        self = candidate
    }

    public var key: Int { year * 10000 + month * 100 + day }

    /// Whole days from `self` to `other` (positive when `other` is later). Computed on a UTC
    /// Gregorian calendar so daylight saving never changes the result.
    public func days(until other: LocalDay) -> Int {
        guard let a = utcDate, let b = other.utcDate else { return 0 }
        return Self.utcCalendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    public func adding(days: Int) -> LocalDay {
        guard let date = utcDate,
              let shifted = Self.utcCalendar.date(byAdding: .day, value: days, to: date)
        else { return self }
        return LocalDay(date: shifted, calendar: Self.utcCalendar)
    }

    /// `hour`:`minute` on this day in `calendar`'s time zone; by default noon, which exists on every
    /// day, for formatting and date pickers. The day's parts are Gregorian, so never put them in a
    /// `DateComponents` of the user's own calendar.
    public func date(hour: Int = 12, minute: Int = 0, calendar: Calendar = .current) -> Date? {
        calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0))
    }

    public static func today(calendar: Calendar = .current, now: Date = .now) -> LocalDay {
        LocalDay(date: now, calendar: calendar)
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool { lhs.key < rhs.key }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Midnight UTC of this day, or nil when the components are not a valid date.
    private var utcDate: Date? {
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = Self.utcCalendar.date(from: components),
              Self.utcCalendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return date
    }
}

extension Calendar {
    /// The Gregorian calendar with this calendar's time zone: what day keys and exports are written in.
    public var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
