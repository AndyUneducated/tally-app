import Foundation

public struct NumericSummary: Sendable, Equatable {
    public var sum: Double
    public var mean: Double
    public var min: Double
    public var max: Double
}

/// How long the period of each `SeriesPoint` is.
public enum SeriesPeriod: Sendable, Equatable {
    case day, week, month
}

/// A point of a field's line chart: the mean of the values in the period starting at `start`
/// (a day, a week or a month: see `FieldStatistics.seriesPeriod`).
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

    public init(id: UUID, label: String, isRemoved: Bool, count: Int) {
        self.id = id
        self.label = label
        self.isRemoved = isRemoved
        self.count = count
    }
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
    /// Per day for up to a month of history, per week (from the locale's first weekday) for up
    /// to half a year, per month beyond: a readable line however long the history.
    public var seriesPeriod = SeriesPeriod.day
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

    static func compute(_ snapshot: StatisticsSnapshot, today: LocalDay, firstWeekday: Int) -> [FieldStatistics] {
        let ordered = snapshot.fields.filter { !$0.isDisabled }.sorted { $0.sortIndex < $1.sortIndex }
            + snapshot.fields.filter(\.isDisabled).sorted { $0.sortIndex < $1.sortIndex }
        return ordered.map { compute($0, entries: snapshot.entries, today: today, firstWeekday: firstWeekday) }
    }

    private static func compute(
        _ field: StatsField, entries: [StatsEntry], today: LocalDay, firstWeekday: Int
    ) -> FieldStatistics {
        var result = FieldStatistics(field: field, filled: 0, total: entries.count)
        let values = entries.compactMap { entry in entry.values[field.id].map { (min(entry.day, today), $0) } }
        result.filled = values.count
        switch field.type {
        case .number, .count, .duration, .rating:
            let numbers = values.compactMap { day, value -> (LocalDay, Double)? in
                if case .number(let n) = value, field.accepts(n) { return (day, n) } else { return nil }
            }
            result.filled = numbers.count
            result.numeric = summary(numbers.map(\.1))
            (result.series, result.seriesPeriod) = series(numbers, firstWeekday: firstWeekday)
            if field.type == .rating {
                var distribution = [Int](repeating: 0, count: max(field.ratingMax, 1))
                for (_, n) in numbers {
                    let i = StatisticsText.clampedInt(n) - 1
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
            (result.series, result.seriesPeriod) = series(points, firstWeekday: firstWeekday)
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

    /// The mean per period, oldest first. The period follows the span of the history:
    /// up to 31 days per day, up to 182 days per week, longer per month.
    static func series(_ points: [(LocalDay, Double)], firstWeekday: Int) -> ([SeriesPoint], SeriesPeriod) {
        guard let first = points.map(\.0).min(), let last = points.map(\.0).max() else { return ([], .day) }
        let span = last.ordinal - first.ordinal
        let period: SeriesPeriod = span <= 31 ? .day : span <= 182 ? .week : .month
        let groups = Dictionary(grouping: points) { point -> LocalDay in
            switch period {
            case .day: point.0
            case .week: point.0.startOfWeek(firstWeekday: firstWeekday)
            case .month: point.0.startOfMonth
            }
        }
        let series = groups.map { start, values in
            SeriesPoint(start: start, value: values.reduce(0) { $0 + $1.1 } / Double(values.count))
        }.sorted { $0.start < $1.start }
        return (series, period)
    }
}
