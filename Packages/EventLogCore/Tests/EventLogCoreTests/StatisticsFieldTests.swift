import Testing
import Foundation
@testable import EventLogCore

@Test func numberFieldExcludesUnsetValuesAndReportsSampleSize() throws {
    let price = field("Price", .number)
    let list = [
        entry(20261101, [price.id: .number(20)]),
        entry(20261101, [price.id: .number(30)]),
        entry(20261105, [price.id: .number(-4)]),
        entry(20261110),                                  // unset, not zero
        entry(20261111),
    ]
    let f = try #require(stats(list, fields: [price]).fields.first)
    #expect(f.filled == 3)
    #expect(f.total == 5)
    let n = try #require(f.numeric)
    #expect(n.sum == 46)
    #expect(abs(n.mean - 46.0 / 3) < 1e-9)
    #expect(n.min == -4)
    #expect(n.max == 30)
    // One point per day: the mean of that day's values.
    #expect(f.series == [SeriesPoint(start: day(20261101), value: 25), SeriesPoint(start: day(20261105), value: -4)])
    #expect(f.seriesPeriod == .day)
}

@Test func countAndDurationAreNumeric() throws {
    let pills = field("Pills", .count, sort: 0)
    let lasted = field("Lasted", .duration, sort: 1)
    let list = [entry(20261101, [pills.id: .number(2), lasted.id: .number(90)]), entry(20261102, [pills.id: .number(0)])]
    let s = stats(list, fields: [pills, lasted])
    #expect(s.fields.map(\.field.id) == [pills.id, lasted.id])
    #expect(s.fields[0].numeric?.sum == 2)
    #expect(s.fields[0].filled == 2)       // 0 is a value, not unset
    #expect(s.fields[1].numeric?.mean == 90)
    #expect(s.fields[1].filled == 1)
}

@Test func numberWithNoValuesHasNoSummary() throws {
    let price = field("Price", .number)
    let f = try #require(stats(entries([20261101]), fields: [price]).fields.first)
    #expect(f.filled == 0 && f.total == 1)
    #expect(f.numeric == nil)
    #expect(f.series.isEmpty)
}

@Test func longSeriesIsAveragedByMonth() throws {
    let weight = field("Weight", .number)
    let start = day(20250101)
    let list = (0..<300).map { i in StatsEntry(day: start.adding(days: i), hour: nil, values: [weight.id: .number(Double(i % 2))]) }
    let f = try #require(stats(list, fields: [weight]).fields.first)
    #expect(f.seriesPeriod == .month)
    #expect(f.series.first?.start == day(20250101))
    #expect(f.series.count == 10)    // Jan ... Oct 2025
}

@Test func ratingMeanDistributionAndTrend() throws {
    let pain = field("Pain", .rating, ratingMax: 5)
    let list = [entry(20261101, [pain.id: .number(5)]), entry(20261102, [pain.id: .number(3)]),
                entry(20261102, [pain.id: .number(4)]), entry(20261103)]
    let f = try #require(stats(list, fields: [pain]).fields.first)
    #expect(f.filled == 3 && f.total == 4)
    #expect(f.numeric?.mean == 4)
    #expect(f.ratingDistribution == [0, 0, 1, 1, 1])
    #expect(f.series == [SeriesPoint(start: day(20261101), value: 5), SeriesPoint(start: day(20261102), value: 3.5)])
}

@Test func scaleDistributionInLevelOrderIncludingARemovedLevel() throws {
    let mild = FieldOption(label: "Mild"), medium = FieldOption(label: "Medium", isRemoved: true), severe = FieldOption(label: "Severe")
    let level = field("Severity", .scale, options: [mild, medium, severe])
    let list = [entry(20261101, [level.id: .options([severe.id])]), entry(20261101, [level.id: .options([mild.id])]),
                entry(20261102, [level.id: .options([medium.id])]), entry(20261103)]
    let f = try #require(stats(list, fields: [level]).fields.first)
    #expect(f.filled == 3 && f.total == 4)
    #expect(f.options.map(\.label) == ["Mild", "Medium", "Severe"])
    #expect(f.options.map(\.count) == [1, 1, 1])
    #expect(f.options[1].isRemoved)
    // Mean level over time, levels numbered from 1.
    #expect(f.series == [SeriesPoint(start: day(20261101), value: 2), SeriesPoint(start: day(20261102), value: 2)])
}

@Test func singleChoiceSharesCountARemovedOption() throws {
    let a = FieldOption(label: "Joe's"), b = FieldOption(label: "Old shop", isRemoved: true)
    let barber = field("Barber", .singleChoice, options: [a, b])
    let list = [entry(20261101, [barber.id: .options([a.id])]), entry(20261102, [barber.id: .options([b.id])]),
                entry(20261103, [barber.id: .options([b.id])]), entry(20261104)]
    let f = try #require(stats(list, fields: [barber]).fields.first)
    #expect(f.filled == 3 && f.total == 4)
    #expect(f.options.map(\.label) == ["Joe's", "Old shop"])
    #expect(f.options.map(\.count) == [1, 2])
}

@Test func booleanCountsYesAndNoButNotUnset() throws {
    let med = field("Took medicine", .boolean)
    let list = [entry(20261101, [med.id: .bool(true)]), entry(20261102, [med.id: .bool(false)]),
                entry(20261103, [med.id: .bool(true)]), entry(20261104)]
    let f = try #require(stats(list, fields: [med]).fields.first)
    #expect(f.yes == 2 && f.no == 1)
    #expect(f.filled == 3 && f.total == 4)
}

@Test func tagsAreRankedByFrequency() throws {
    let late = FieldOption(label: "Late night"), stress = FieldOption(label: "Stress"), wine = FieldOption(label: "Wine", isRemoved: true)
    let tags = field("Triggers", .multiTag, options: [late, stress, wine])
    let list = [entry(20261101, [tags.id: .options([stress.id, wine.id])]), entry(20261102, [tags.id: .options([stress.id])]),
                entry(20261103, [tags.id: .options([wine.id, stress.id])]), entry(20261104)]
    let f = try #require(stats(list, fields: [tags]).fields.first)
    #expect(f.filled == 3 && f.total == 4)
    #expect(f.options.map(\.label) == ["Stress", "Wine"])     // unused tags are left out
    #expect(f.options.map(\.count) == [3, 2])
}

@Test func textReportsOnlyHowManyAreFilled() throws {
    let notes = field("Notes", .text)
    let list = [entry(20261101, [notes.id: .text("hi")]), entry(20261102)]
    let f = try #require(stats(list, fields: [notes]).fields.first)
    #expect(f.filled == 1 && f.total == 2)
    #expect(f.numeric == nil && f.options.isEmpty && f.series.isEmpty)
}

@Test func disabledFieldsComeAfterActiveOnes() {
    let hidden = field("Old", .number, sort: 0, disabled: true)
    let b = field("B", .number, sort: 2)
    let a = field("A", .count, sort: 1)
    let s = stats([], fields: [hidden, b, a])
    #expect(s.fields.map(\.field.name) == ["A", "B", "Old"])
}

@Test func groupComparisonSplitsNumbersBySingleChoiceAndBoolean() throws {
    let joe = FieldOption(label: "Joe's"), old = FieldOption(label: "Old shop", isRemoved: true), never = FieldOption(label: "Never used")
    let barber = field("Barber", .singleChoice, sort: 1, options: [joe, old, never])
    let tip = field("Tipped", .boolean, sort: 2)
    let price = field("Price", .number, sort: 0)
    let notes = field("Notes", .text, sort: 3)
    let list = [
        entry(20261101, [price.id: .number(20), barber.id: .options([joe.id]), tip.id: .bool(true)]),
        entry(20261102, [price.id: .number(30), barber.id: .options([joe.id]), tip.id: .bool(false)]),
        entry(20261103, [price.id: .number(50), barber.id: .options([old.id])]),
        entry(20261104, [barber.id: .options([never.id])]),          // no price: not in any group
        entry(20261105, [price.id: .number(99)]),                    // no barber: left out
    ]
    let s = stats(list, fields: [price, barber, tip, notes])
    #expect(s.comparisons.count == 2)
    let byBarber = try #require(s.comparisons.first { $0.groupField.id == barber.id })
    #expect(byBarber.valueField.id == price.id)
    #expect(byBarber.rows.map(\.key) == [.option(id: joe.id, label: "Joe's", isRemoved: false),
                                         .option(id: old.id, label: "Old shop", isRemoved: true)])
    #expect(byBarber.rows.map(\.mean) == [25, 50])
    #expect(byBarber.rows.map(\.count) == [2, 1])
    let byTip = try #require(s.comparisons.first { $0.groupField.id == tip.id })
    #expect(byTip.rows.map(\.key) == [.yes, .no])
    #expect(byTip.rows.map(\.mean) == [20, 30])
}

@Test func noComparisonWithoutAnyGroupedValue() {
    let price = field("Price", .number)
    let tip = field("Tipped", .boolean, sort: 1)
    let s = stats([entry(20261101, [price.id: .number(5)]), entry(20261102, [tip.id: .bool(true)])], fields: [price, tip])
    #expect(s.comparisons.isEmpty)
}

@Test func mediumSeriesIsAveragedByWeekFromTheLocaleWeekStart() throws {
    let weight = field("Weight", .number)
    // Mon Nov 2 2026 ... about three months: weekly means.
    let list = (0..<90).map { i in StatsEntry(day: day(20260803).adding(days: i), hour: nil, values: [weight.id: .number(Double(i))]) }
    let monday = try #require(stats(list, fields: [weight], firstWeekday: 2).fields.first)
    #expect(monday.seriesPeriod == .week)
    #expect(monday.series.first == SeriesPoint(start: day(20260803), value: 3))       // Mon Aug 3: days 0...6
    let sunday = try #require(stats(list, fields: [weight], firstWeekday: 1).fields.first)
    #expect(sunday.series.first == SeriesPoint(start: day(20260802), value: 2.5))     // Sun Aug 2: days 0...5
}

@Test func shortSeriesStaysDaily() throws {
    let weight = field("Weight", .number)
    let list = [entry(20261101, [weight.id: .number(1)]), entry(20261201, [weight.id: .number(2)])]
    let f = try #require(stats(list, fields: [weight], today: 20261215).fields.first)
    #expect(f.seriesPeriod == .day)       // a span of 31 days
    #expect(f.series.count == 2)
}
