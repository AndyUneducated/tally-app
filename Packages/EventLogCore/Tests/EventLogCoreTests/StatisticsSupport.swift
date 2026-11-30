import Foundation
@testable import EventLogCore

/// Short helpers for the statistics tests: days by key, entries and fields as plain values.
func day(_ key: Int) -> LocalDay { LocalDay(key: key)! }

func entry(_ key: Int, hour: Int? = nil, _ values: [UUID: StatsValue] = [:]) -> StatsEntry {
    StatsEntry(day: day(key), hour: hour, values: values)
}

func entries(_ keys: [Int]) -> [StatsEntry] { keys.map { entry($0) } }

func field(
    _ name: String, _ type: FieldType, sort: Int = 0, disabled: Bool = false, ratingMax: Int = 5,
    options: [FieldOption] = []
) -> StatsField {
    StatsField(id: UUID(), name: name, type: type, isDisabled: disabled, sortIndex: sort, unit: nil, decimals: 2,
               ratingMax: ratingMax, options: options)
}

func stats(
    _ entries: [StatsEntry], fields: [StatsField] = [], tracksTime: Bool = false,
    today: Int = 20261130, firstWeekday: Int = 2
) -> ProjectStatistics {
    ProjectStatistics.compute(
        StatisticsSnapshot(tracksTime: tracksTime, fields: fields, entries: entries),
        today: day(today), firstWeekday: firstWeekday)
}
