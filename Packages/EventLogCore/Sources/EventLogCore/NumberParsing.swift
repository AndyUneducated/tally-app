import Foundation

/// Locale-aware reading and writing of the numbers people type into number fields.
public enum NumberParsing {
    /// Trims whitespace, then reads the whole text using the locale's decimal and grouping
    /// separators. Negative numbers are allowed. Empty text, trailing junk, and non-finite
    /// results (NaN, infinity, overflow) return nil.
    public static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.isLenient = false
        guard let value = formatter.number(from: trimmed)?.doubleValue, value.isFinite else { return nil }
        return value
    }

    /// Exactly `decimals` fraction digits, the locale's decimal separator, no grouping (so the
    /// result is what a user would type and `parse` reads it back).
    public static func format(_ value: Double, decimals: Int, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = max(0, decimals)
        formatter.maximumFractionDigits = max(0, decimals)
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// A sample value for a number box's placeholder, with exactly `decimals` fraction digits
    /// (0 to 3; more is treated as 3): "37", "37.5", "37.25", "37.125".
    public static func example(decimals: Int, locale: Locale = .current) -> String {
        let places = min(max(decimals, 0), 3)
        return format([37, 37.5, 37.25, 37.125][places], decimals: places, locale: locale)
    }
}
