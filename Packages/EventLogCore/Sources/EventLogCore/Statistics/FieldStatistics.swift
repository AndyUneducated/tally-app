import Foundation

public struct NumericSummary: Sendable, Equatable {
    public var sum: Double
    public var mean: Double
    public var min: Double
    public var max: Double
}

/// A point of a field's line chart: the mean of the values in the period starting at `start`
/// (one day, or one month for a long history).
public struct SeriesPoint: Sendable, Equatable, Hashable {
    public var start: LocalDay
    public var value: Double

    public init(start: LocalDay, value: Double) {
        self.start = start
        self.value = value
    }
}

/// How many entries chose an option (a scale level, a choice, a tag).
public struct OptionCount: Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var label: String
    public var isRemoved: Bool
    public var count: Int
}

/// Spec 5.2's statistics for one field. Only set values count; `filled` of `total` is the sample
/// size to show next to every figure (spec 5.3).
public struct FieldStatistics: Sendable, Equatable, Identifiable {
    public var field: StatsField
    public var filled: Int
    public var total: Int
    /// number, count, duration, rating: sum, mean, min, max. nil when nothing is filled.
    public var numeric: NumericSummary?
    /// number, count, duration, rating: the value over time; scale: the mean level (1 = first).
    public var series: [SeriesPoint] = []
    /// True when `series` is per month rather than per day.
    public var seriesByMonth = false
    /// scale: every level in level order (removed ones too, under their label);
    /// single choice: options that were chosen, in option order; multi-tag: tags that were used,
    /// most frequent first.
    public var options: [OptionCount] = []
    /// rating: how many entries gave 1, 2, … `ratingMax`.
    public var ratingDistribution: [Int] = []
    /// boolean.
    public var yes = 0
    public var no = 0

    public var id: UUID { field.id }

    static func compute(_ snapshot: StatisticsSnapshot, today: LocalDay) -> [FieldStatistics] {
        let ordered = snapshot.fields.filter { !$0.isDisabled }.sorted { $0.sortIndex < $1.sortIndex }
            + snapshot.fields.filter(\.isDisabled).sorted { $0.sortIndex < $1.sortIndex }
        return ordered.map { compute($0, entries: snapshot.entries, today: today) }
    }

    private static func compute(_ field: StatsField, entries: [StatsEntry], today: LocalDay) -> FieldStatistics {
        var result = FieldStatistics(field: field, filled: 0, total: entries.count)
        let values = entries.compactMap { entry in entry.values[field.id].map { (min(entry.day, today), $0) } }
        result.filled = values.count
        switch field.type {
        case .number, .count, .duration, .rating:
            let numbers = values.compactMap { day, value -> (LocalDay, Double)? in
                if case .number(let n) = value { return (day, n) } else { return nil }
            }
            result.filled = numbers.count
            result.numeric = summary(numbers.map(\.1))
            (result.series, result.seriesByMonth) = series(numbers)
            if field.type == .rating {
                var distribution = [Int](repeating: 0, count: max(field.ratingMax, 1))
                for (_, n) in numbers {
                    let i = Int(n.rounded()) - 1
                    if distribution.indices.contains(i) { distribution[i] += 1 }
                }
                result.ratingDistribution = distribution
            }
        case .scale:
            let levels = Dictionary(field.options.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            var counts = [Int](repeating: 0, count: field.options.count)
            var points: [(LocalDay, Double)] = []
            for (day, value) in values {
                guard case .options(let ids) = value, let level = ids.first.flatMap({ levels[$0] }) else { continue }
                counts[level] += 1
                points.append((day, Double(level + 1)))
            }
            result.filled = points.count
            result.options = field.options.enumerated().map {
                OptionCount(id: $1.id, label: $1.label, isRemoved: $1.isRemoved, count: counts[$0])
            }
            (result.series, result.seriesByMonth) = series(points)
        case .singleChoice, .multiTag:
            var counts: [UUID: Int] = [:]
            var filled = 0
            for (_, value) in values {
                guard case .options(let ids) = value else { continue }
                let known = Set(ids).filter { id in field.options.contains { $0.id == id } }
                if known.isEmpty { continue }
                filled += 1
                for id in known { counts[id, default: 0] += 1 }
            }
            result.filled = filled
            let used = field.options.compactMap { option in
                counts[option.id].map { OptionCount(id: option.id, label: option.label, isRemoved: option.isRemoved, count: $0) }
            }
            // Multi-tag: a ranking (stable, so ties keep the option order).
            result.options = field.type == .multiTag
                ? used.enumerated().sorted { ($0.element.count, -$0.offset) > ($1.element.count, -$1.offset) }.map(\.element)
                : used
        case .boolean:
            for (_, value) in values { if case .bool(let flag) = value { if flag { result.yes += 1 } else { result.no += 1 } } }
            result.filled = result.yes + result.no
        case .text:
            break
        }
        return result
    }

    static func summary(_ numbers: [Double]) -> NumericSummary? {
        guard let low = numbers.min(), let high = numbers.max() else { return nil }
        let sum = numbers.reduce(0, +)
        return NumericSummary(sum: sum, mean: sum / Double(numbers.count), min: low, max: high)
    }

    /// The mean per day, oldest first; per month when there are more than
    /// `ProjectStatistics.dailySeriesLimit` days, so a long history stays readable and light.
    static func series(_ points: [(LocalDay, Double)]) -> ([SeriesPoint], Bool) {
        let byDay = Dictionary(grouping: points, by: \.0)
        let byMonth = byDay.count > ProjectStatistics.dailySeriesLimit
        let groups = byMonth ? Dictionary(grouping: points, by: { $0.0.startOfMonth }) : byDay
        let series = groups.map { start, values in
            SeriesPoint(start: start, value: values.reduce(0) { $0 + $1.1 } / Double(values.count))
        }.sorted { $0.start < $1.start }
        return (series, byMonth)
    }
}
