import Foundation

/// Numbers written on the statistics screens. In Core so the rounding rules are tested.
public enum StatisticsText {
    /// The largest magnitude any statistic is shown with; also keeps `Int(_:)` from trapping.
    static let limit = 1e15

    /// Rounded to the nearest whole number, clamped to ±1e15; NaN gives 0. Never traps.
    public static func clampedInt(_ value: Double) -> Int {
        guard !value.isNaN else { return 0 }
        return Int(min(max(value.rounded(), -limit), limit))
    }

    /// A mean: the field's decimals but at least one, trailing zeros dropped, halves rounded
    /// away from zero ("10.5" for a whole-number field, never "10").
    public static func mean(_ value: Double, decimals: Int, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(0...max(decimals, 1)))
            .rounded(rule: .toNearestOrAwayFromZero).locale(locale))
    }

    /// A whole percentage of `part` in `whole`, halves away from zero ("13%" for 1 of 8).
    public static func percent(_ part: Int, of whole: Int, locale: Locale = .current) -> String {
        guard whole > 0 else { return "–" }
        return (Double(part) / Double(whole))
            .formatted(.percent.precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero).locale(locale))
    }

    /// Entries per week or month: one decimal from 1 up, two significant digits below 1,
    /// and "<0.1" below that (never a misleading "0").
    public static func frequency(_ value: Double, locale: Locale = .current) -> String {
        if value > 0 && value < 0.1 {
            return "<" + 0.1.formatted(.number.precision(.fractionLength(1)).locale(locale))
        }
        let style = value < 1
            ? FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...2))
            : .number.precision(.fractionLength(0...1))
        return value.formatted(style.rounded(rule: .toNearestOrAwayFromZero).locale(locale))
    }
}
