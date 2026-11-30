import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private func makeStore() throws -> (ModelContext, ProjectService, EntryService) {
    let context = ModelContext(try Store.container(inMemory: true))
    return (context, ProjectService(context: context), EntryService(context: context))
}

private func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: zone)!
    return c
}

@Test @MainActor func snapshotReadsFieldsEntriesAndOnlySetValues() throws {
    let (_, projects, log) = try makeStore()
    let p = try projects.createProject(name: "Haircut")
    p.tracksTime = true
    let price = try projects.addField(to: p, name: "Price", type: .number)
    let barber = try projects.addField(to: p, name: "Barber", type: .singleChoice)
    let joe = try projects.addOption(to: barber, label: "Joe's")
    let notes = try projects.addField(to: p, name: "Notes", type: .text)
    notes.isDisabled = true
    let a = try log.logPast(p, on: day(20261101))
    try log.setValue(.number(25), for: price, in: a)
    try log.setValue(.options([joe.id]), for: barber, in: a)
    try log.setValue(.text(""), for: notes, in: a)               // empty text is unset
    let instant = calendar("UTC").date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 7, minute: 30))!
    try log.logNow(p, now: instant, calendar: calendar("UTC"))

    let s = StatisticsSnapshot(project: p, calendar: calendar("UTC"))
    #expect(s.tracksTime)
    #expect(s.fields.map(\.name) == ["Price", "Barber", "Notes"])
    #expect(s.fields[1].options.map(\.label) == ["Joe's"])
    #expect(s.fields[2].isDisabled)
    let first = try #require(s.entries.first { $0.day == day(20261101) })
    #expect(first.hour == nil)
    #expect(first.values == [price.id: .number(25), barber.id: .options([joe.id])])
    let second = try #require(s.entries.first { $0.day == day(20261102) })
    #expect(second.hour == 7)
    #expect(second.values.isEmpty)
}

/// Statistics come from day keys, never from instants: reading the same store in another time
/// zone (after travelling) gives the same day-based numbers. Only the hour of day follows the
/// clock of the reader.
@Test @MainActor func statisticsDoNotDependOnTheTimeZone() throws {
    let (_, projects, log) = try makeStore()
    let p = try projects.createProject(name: "Run")
    let tokyo = calendar("Asia/Tokyo")
    // 23:30 in Tokyo on Nov 1 is still Oct 31 in UTC and in New York.
    let late = tokyo.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 30))!
    try log.logNow(p, now: late, calendar: tokyo)
    try log.logPast(p, on: day(20261030))
    try log.logPast(p, on: day(20261031))

    let compute = { (zone: String) in
        ProjectStatistics.compute(StatisticsSnapshot(project: p, calendar: calendar(zone)), today: day(20261130), firstWeekday: 2)
    }
    let inTokyo = compute("Asia/Tokyo"), inNewYork = compute("America/New_York")
    #expect(inTokyo.monthly == inNewYork.monthly)
    #expect(inTokyo.intervals == inNewYork.intervals)
    #expect(inTokyo.weekdays == inNewYork.weekdays)
    #expect(inTokyo.heatmap == inNewYork.heatmap)
    #expect(inTokyo.monthly.last?.count == 1)              // Nov 1, as logged
    #expect(inTokyo.intervals.longest == 1 && inTokyo.intervals.distinctDays == 3)
}

@Test @MainActor func singleEntryProjectFromTheStore() throws {
    let (_, projects, log) = try makeStore()
    let p = try projects.createProject(name: "Once")
    try log.logPast(p, on: day(20261125))
    let s = ProjectStatistics.compute(StatisticsSnapshot(project: p), today: day(20261130), firstWeekday: 2)
    #expect(s.totalEntries == 1)
    #expect(s.intervals.sinceLast == 5)
    #expect(!s.intervals.hasEnoughData)
    #expect(s.thisMonth == 1)
}

/// A sanity check, not a benchmark: 5,000 entries with several fields compute well within a second
/// on any machine that runs the tests (the bound is generous so it never flakes).
@Test func fiveThousandEntriesComputeQuickly() {
    let low = FieldOption(label: "Low"), high = FieldOption(label: "High")
    let fields = [field("Price", .number, sort: 0), field("Level", .scale, sort: 1, options: [low, high]),
                  field("Shop", .singleChoice, sort: 2, options: [low, high]), field("Ok", .boolean, sort: 3),
                  field("Tags", .multiTag, sort: 4, options: [low, high]), field("Stars", .rating, sort: 5)]
    let start = day(20120101)
    let list = (0..<5000).map { i in
        StatsEntry(day: start.adding(days: i), hour: i % 24, values: [
            fields[0].id: .number(Double(i % 97)), fields[1].id: .options([i % 2 == 0 ? low.id : high.id]),
            fields[2].id: .options([i % 3 == 0 ? low.id : high.id]), fields[3].id: .bool(i % 5 == 0),
            fields[4].id: .options([low.id, high.id]), fields[5].id: .number(Double(i % 5 + 1)),
        ])
    }
    let snapshot = StatisticsSnapshot(tracksTime: true, fields: fields, entries: list)
    let clock = ContinuousClock()
    var result: ProjectStatistics?
    let elapsed = clock.measure {
        result = ProjectStatistics.compute(snapshot, today: start.adding(days: 5000), firstWeekday: 2)
    }
    #expect(result?.totalEntries == 5000)
    #expect(result?.fields.count == 6)
    #expect(result?.comparisons.count == 2)
    #expect(elapsed < .seconds(3))
}
