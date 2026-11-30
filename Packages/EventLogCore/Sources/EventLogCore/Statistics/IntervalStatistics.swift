import Foundation

/// Gaps between the distinct days that have entries (spec 7.1): several entries on one day make
/// one day, so they never create a 0-day interval.
public struct IntervalStatistics: Sendable, Equatable {
    public var distinctDays: Int
    /// Days from the last entry's day to today; nil without entries.
    public var sinceLast: Int?
    /// The rest need at least two distinct days.
    public var average: Double?
    public var median: Double?
    public var shortest: Int?
    public var longest: Int?

    public var hasEnoughData: Bool { distinctDays >= 2 }

    /// - Parameter distinctOrdinals: sorted ascending, no repeats, none after `today`.
    init(distinctOrdinals days: [Int], today: Int) {
        distinctDays = days.count
        sinceLast = days.last.map { max(0, today - $0) }
        guard days.count >= 2 else { return }
        let gaps = zip(days.dropFirst(), days).map { $0 - $1 }
        average = Double(days.last! - days.first!) / Double(gaps.count)
        median = Self.median(gaps.map(Double.init))
        shortest = gaps.min()
        longest = gaps.max()
    }

    /// The middle value; the mean of the middle two for an even count. nil when empty.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
