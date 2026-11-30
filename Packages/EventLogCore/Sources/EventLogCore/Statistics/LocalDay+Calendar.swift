import Foundation

/// Calendar arithmetic on `LocalDay` with plain integers (no `Calendar`, no time zone), so the
/// statistics stay fast over thousands of entries and never shift with the clock.
extension LocalDay {
    /// Days since 1970-01-01 (proleptic Gregorian; negative before). Howard Hinnant's
    /// days-from-civil algorithm.
    public var ordinal: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// The day `ordinal` days after 1970-01-01.
    public init(ordinal: Int) {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(year: yoe + era * 400 + (m <= 2 ? 1 : 0), month: m, day: d)
    }

    /// `Calendar`'s numbering: 1 = Sunday … 7 = Saturday.
    public var weekday: Int {
        // 1970-01-01 was a Thursday (5).
        ((ordinal + 4) % 7 + 7) % 7 + 1
    }

    /// The first day of the week holding this day, for a week that starts on `firstWeekday`
    /// (1 = Sunday, 2 = Monday, as `Calendar.firstWeekday`).
    public func startOfWeek(firstWeekday: Int) -> LocalDay {
        LocalDay(ordinal: ordinal - (weekday - firstWeekday + 7) % 7)
    }

    public var startOfMonth: LocalDay { LocalDay(year: year, month: month, day: 1) }

    /// The first day of the month `months` months away from this day's month.
    public func addingMonths(_ months: Int) -> LocalDay {
        let index = year * 12 + (month - 1) + months
        let y = index >= 0 ? index / 12 : (index - 11) / 12
        return LocalDay(year: y, month: index - y * 12 + 1, day: 1)
    }
}
