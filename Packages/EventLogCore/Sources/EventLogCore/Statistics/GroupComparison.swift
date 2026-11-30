import Foundation

/// A group in a comparison: a single-choice option (removed ones keep their label) or a
/// yes / no answer.
public enum GroupKey: Sendable, Equatable, Hashable {
    case option(id: UUID, label: String, isRemoved: Bool)
    case yes
    case no
}

public struct GroupRow: Sendable, Equatable, Hashable {
    public var key: GroupKey
    public var mean: Double
    /// How many values the mean is over.
    public var count: Int
}

/// The mean of a number, count or duration field split by a single-choice or boolean field
/// ("Average price by barber", spec 7.1). Only entries with both values count; only groups with
/// at least one value are listed.
public struct GroupComparison: Sendable, Equatable, Identifiable {
    public var valueField: StatsField
    public var groupField: StatsField
    /// Option order for a choice; yes, then no, for a boolean.
    public var rows: [GroupRow]

    public var id: String { "\(valueField.id)-\(groupField.id)" }

    /// - Parameter fields: in display order (active, then disabled); comparisons follow it.
    static func compute(_ snapshot: StatisticsSnapshot, fields: [StatsField]) -> [GroupComparison] {
        let valueFields = fields.filter { [.number, .count, .duration].contains($0.type) }
        let groupFields = fields.filter { $0.type == .singleChoice || $0.type == .boolean }
        var result: [GroupComparison] = []
        for valueField in valueFields {
            for groupField in groupFields {
                var sums: [GroupKey: (Double, Int)] = [:]
                for entry in snapshot.entries {
                    guard case .number(let n)? = entry.values[valueField.id],
                          let key = key(entry.values[groupField.id], in: groupField) else { continue }
                    let (sum, count) = sums[key] ?? (0, 0)
                    sums[key] = (sum + n, count + 1)
                }
                let order: [GroupKey] = groupField.type == .boolean
                    ? [.yes, .no]
                    : groupField.options.map { .option(id: $0.id, label: $0.label, isRemoved: $0.isRemoved) }
                let rows = order.compactMap { key in sums[key].map { GroupRow(key: key, mean: $0.0 / Double($0.1), count: $0.1) } }
                if !rows.isEmpty { result.append(GroupComparison(valueField: valueField, groupField: groupField, rows: rows)) }
            }
        }
        return result
    }

    private static func key(_ value: StatsValue?, in field: StatsField) -> GroupKey? {
        switch value {
        case .bool(let flag)?:
            return flag ? .yes : .no
        case .options(let ids)?:
            guard let option = ids.first.flatMap({ id in field.options.first { $0.id == id } }) else { return nil }
            return .option(id: option.id, label: option.label, isRemoved: option.isRemoved)
        default:
            return nil
        }
    }
}
