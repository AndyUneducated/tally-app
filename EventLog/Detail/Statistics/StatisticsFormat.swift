import EventLogCore
import Foundation
import SwiftUI

/// How statistics are written: locale-aware numbers, field values with their units, and days
/// turned into dates for labels and charts.
enum StatisticsFormat {
    /// A whole number with the locale's grouping: "1,234".
    static func count(_ value: Int) -> String {
        value.formatted(.number)
    }

    /// At most `digits` fraction digits, trailing zeros dropped, halves away from zero: "4.5", "12".
    static func decimal(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...max(0, digits))).rounded(rule: .toNearestOrAwayFromZero))
    }

    /// A percentage of `part` in `whole`, whole percent, halves away from zero: "45%".
    static func percent(_ part: Int, of whole: Int) -> String {
        StatisticsText.percent(part, of: whole)
    }

    /// A field value as the history writes it: number with its decimals and unit, a count, a
    /// duration, a rating. `isMean` allows one more decimal for counts and ratings.
    static func value(_ number: Double, field: StatsField, isMean: Bool = false) -> String {
        switch field.type {
        case .duration:
            return DurationText.format(minutes: number)
        case .count, .rating:
            return isMean ? StatisticsText.mean(number, decimals: 0) : count(StatisticsText.clampedInt(number))
        default:
            // A mean keeps at least one decimal, so 10.5 never reads "10" on a whole-number field.
            let text = isMean
                ? StatisticsText.mean(number, decimals: field.decimals)
                : number.formatted(.number.precision(.fractionLength(0...max(0, field.decimals)))
                    .rounded(rule: .toNearestOrAwayFromZero))
            guard let unit = field.unit, !unit.isEmpty else { return text }
            return "\(text)\u{00A0}\(unit)"
        }
    }

    /// Noon on `day` in the user's calendar, for formatting and charts.
    static func date(_ day: LocalDay, calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
    }

    /// "Nov 3, 2026" (in the user's language and order).
    static func fullDate(_ day: LocalDay) -> String {
        date(day).formatted(.dateTime.year().month(.abbreviated).day())
    }

    /// "Nov 3".
    static func shortDate(_ day: LocalDay) -> String {
        date(day).formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Nov".
    static func month(_ day: LocalDay) -> String {
        date(day).formatted(.dateTime.month(.abbreviated))
    }

    /// "Mon" / "周一" for 1 = Sunday … 7 = Saturday.
    static func weekday(_ weekday: Int, calendar: Calendar = .current) -> String {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
    }
}
