import Foundation

/// The one rule for which numbers a field can hold. Every way a value gets in (typing, the
/// steppers, Siri, the widget, importing an export or a CSV table) and the statistics use it, so
/// whatever can be stored can also be exported and imported back.
///
/// A rating is a whole number from 1 to its maximum; a count a whole number 0 ... `limit`; a
/// duration 0 ... `maxDurationMinutes` minutes; any other number finite with |x| <= `limit`.
public enum FieldValueRange {
    /// The largest magnitude of a number or count: a trillion, well inside the range a `Double`
    /// holds exactly to the cent.
    public static let limit = 1e12
    /// The longest duration: 10 million minutes (about 19 years).
    public static let maxDurationMinutes = 1e7

    public static func accepts(_ n: Double, type: FieldType, ratingMax: Int) -> Bool {
        guard n.isFinite else { return false }
        switch type {
        case .number: return abs(n) <= limit
        case .count: return n == n.rounded() && n >= 0 && n <= limit
        case .rating: return n == n.rounded() && n >= 1 && n <= Double(ratingMax)
        case .duration: return n >= 0 && n <= maxDurationMinutes
        case .boolean, .text, .scale, .singleChoice, .multiTag: return false
        }
    }
}
