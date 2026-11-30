import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Precise time: setting an entry's time of day writes `occurredAt` on the entry's own day; the
/// day key never moves, whatever the hour or the daylight saving rules.
@MainActor
struct EntryTimeTests {
    struct Refused: Error {}

    private func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    private func store() throws -> (ModelContext, Project, EntryService) {
        let context = ModelContext(try Store.container(inMemory: true))
        let project = try ProjectService(context: context).createProject(name: "Coffee")
        return (context, project, EntryService(context: context))
    }

    @Test func aBackFilledEntryGetsATimeOnItsOwnDay() throws {
        let (_, project, service) = try store()
        let shanghai = calendar("Asia/Shanghai")
        let entry = try service.logPast(project, on: day(20261120))
        #expect(entry.occurredAt == nil)
        try service.setTime(of: entry, hour: 23, minute: 59, calendar: shanghai)
        #expect(entry.dayKey == 20261120)
        let time = try #require(entry.occurredAt)
        #expect(ISO8601DateFormatter().string(from: time) == "2026-11-20T15:59:00Z")
        #expect(LocalDay(date: time, calendar: shanghai) == day(20261120))
        try service.setTime(of: entry, hour: 0, minute: 0, calendar: shanghai)
        #expect(entry.dayKey == 20261120)
        #expect(ISO8601DateFormatter().string(from: entry.occurredAt!) == "2026-11-19T16:00:00Z")
    }

    @Test func changingTheTimeOfALiveEntryKeepsItsDay() throws {
        let (_, project, service) = try store()
        let ny = calendar("America/New_York")
        let now = ny.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 8, minute: 15))!
        let entry = try service.logNow(project, now: now, calendar: ny)
        try service.setTime(of: entry, hour: 21, minute: 5, calendar: ny)
        #expect(entry.dayKey == 20261130)
        #expect(ny.dateComponents([.year, .month, .day, .hour, .minute], from: entry.occurredAt!)
                == DateComponents(year: 2026, month: 11, day: 30, hour: 21, minute: 5))
    }

    @Test func aTimeSkippedByDaylightSavingStaysOnTheSameDay() throws {
        let (_, project, service) = try store()
        let ny = calendar("America/New_York")
        let entry = try service.logPast(project, on: day(20260308))   // 2:00 -> 3:00
        try service.setTime(of: entry, hour: 2, minute: 30, calendar: ny)
        #expect(entry.dayKey == 20260308)
        #expect(LocalDay(date: entry.occurredAt!, calendar: ny) == day(20260308))
        try service.setTime(of: entry, hour: 1, minute: 30, calendar: ny)   // the repeated hour in autumn is fine too
        #expect(entry.dayKey == 20260308)
    }

    @Test func aRefusedSaveLeavesTheOldTime() throws {
        let (context, project, _) = try store()
        let refusing = EntryService(context: context, save: { _ in throw Refused() })
        let entry = try EntryService(context: context).logPast(project, on: day(20261120))
        #expect(throws: Refused.self) { try refusing.setTime(of: entry, hour: 9, minute: 0) }
        #expect(entry.occurredAt == nil)
        #expect(entry.dayKey == 20261120)
    }

    @Test func outOfRangeTimesAreRefused() throws {
        let (_, project, service) = try store()
        let entry = try service.logPast(project, on: day(20261120))
        #expect(throws: EntryServiceError.invalidTime) { try service.setTime(of: entry, hour: 24, minute: 0) }
        #expect(throws: EntryServiceError.invalidTime) { try service.setTime(of: entry, hour: 9, minute: 60) }
        #expect(entry.occurredAt == nil)
    }
}
