import Foundation
import SwiftData
import Testing
@testable import EventLogCore

@MainActor
struct DayKeyRepairTests {
    private static let zones = ["Asia/Bangkok", "Pacific/Kiritimati", "Pacific/Pago_Pago", "Asia/Kolkata"]
    private nonisolated static let calendars: [Calendar.Identifier] = [
        .buddhist, .japanese, .republicOfChina, .chinese, .hebrew, .persian, .indian, .coptic,
        .ethiopicAmeteMihret, .islamicUmmAlQura, .islamicCivil,
    ]
    private let today = LocalDay(year: 2028, month: 6, day: 1)

    private func calendar(_ id: Calendar.Identifier, _ zone: String) -> Calendar {
        var calendar = Calendar(identifier: id)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// With a time, every calendar's key is repaired to the day the phone showed, also on a device
    /// that has since moved to the Gregorian calendar.
    @Test(arguments: calendars)
    func entriesWithATimeGetTheirDayBack(_ id: Calendar.Identifier) throws {
        for zone in Self.zones {
            let calendar = calendar(id, zone)
            for step in 0..<90 {
                let instant = Date(timeIntervalSince1970: 1_796_000_000 + Double(step) * 5.31 * 86_400)
                let day = LocalDay(date: instant, calendar: calendar)
                let old = DayKeyRepair.oldKey(day, calendar)
                // The less used Islamic calendar is only told apart from the main one by the device.
                var repair = DayKeyRepair(today: today, device: id == .islamicCivil ? id : .gregorian)
                #expect(repair.day(for: old, occurredAt: instant, createdAt: instant) == day, "\(id) \(zone) \(old)")
                #expect(repair.day(for: day.key, occurredAt: instant, createdAt: instant) == nil, "right keys stay")
            }
        }
    }

    /// Without one, the device's calendar tells.
    @Test(arguments: calendars)
    func backFilledEntriesOnThatDeviceGetTheirDayBack(_ id: Calendar.Identifier) throws {
        let calendar = calendar(id, "UTC")
        var repair = DayKeyRepair(today: today, device: id)
        for back in stride(from: 1, through: 360, by: 7) {
            let day = today.adding(days: -back)
            let made = try #require(today.date())
            #expect(repair.day(for: DayKeyRepair.oldKey(day, calendar), occurredAt: nil, createdAt: made) == day, "\(id) \(day)")
            #expect(repair.day(for: day.key, occurredAt: nil, createdAt: made) == nil)
        }
    }

    /// On a Gregorian device nothing ordinary is touched: old days, days the day before or after the
    /// time in another zone, days filled in long after, planned future days.
    @Test func ordinaryKeysAreLeftAlone() throws {
        var repair = DayKeyRepair(today: today, device: .gregorian)
        let made = try #require(LocalDay(year: 2026, month: 12, day: 1).date())
        for day in [LocalDay(year: 1950, month: 5, day: 5), LocalDay(year: 2019, month: 4, day: 30), today, today.adding(days: 40)] {
            #expect(repair.day(for: day.key, occurredAt: nil, createdAt: made) == nil, "\(day)")
        }
        #expect(repair.day(for: 20261130, occurredAt: made, createdAt: made) == nil)
        #expect(repair.day(for: 20260101, occurredAt: made, createdAt: made) == nil, "unexplained: left as it is")
    }

    /// Right days that read as recent in some other calendar (Ethiopic 2019, Saka 1948), as a CSV
    /// import could store on any device.
    @Test(arguments: [Calendar.Identifier.gregorian, .buddhist, .japanese, .republicOfChina, .persian, .islamicUmmAlQura])
    func rightOldDaysAreNotReadInOtherCalendars(_ device: Calendar.Identifier) throws {
        var repair = DayKeyRepair(today: LocalDay(year: 2026, month: 12, day: 26), device: device)
        let made = try #require(LocalDay(year: 2026, month: 12, day: 20).date())
        for key in [20190310, 20180615, 19480210, 17420505, 20120229] {
            #expect(repair.day(for: key, occurredAt: nil, createdAt: made) == nil, "\(key)")
        }
    }

    /// Filled in years late, on a device whose old keys look like ancient days.
    @Test func daysFilledInYearsLateAreRepaired() throws {
        let made = try #require(LocalDay(year: 2026, month: 12, day: 20).date())
        for id in [Calendar.Identifier.japanese, .republicOfChina, .persian, .islamicUmmAlQura] {
            var repair = DayKeyRepair(today: LocalDay(year: 2026, month: 12, day: 26), device: id)
            let day = LocalDay(year: 2023, month: 6, day: 12)
            #expect(repair.day(for: DayKeyRepair.oldKey(day, calendar(id, "UTC")), occurredAt: nil, createdAt: made) == day, "\(id)")
        }
    }

    @Test func aStoreIsRepairedInOneSaveAndOnlyOnce() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let project = try ProjectService(context: context).createProject(name: "A")
        let thai = calendar(.buddhist, "Asia/Bangkok")
        let instant = try #require(ExportDates.parseTimestamp("2028-02-29T03:00:00Z"))
        func add(_ key: Int, _ time: Date?) -> Entry {
            let entry = Entry()
            entry.dayKey = key
            entry.occurredAt = time
            entry.createdAt = instant
            context.insert(entry)
            entry.project = project
            return entry
        }
        let live = add(25710229, instant), filled = add(25710215, nil), right = add(20280228, instant)
        try context.save()
        let service = EntryService(context: context)
        #expect(try service.repairDayKeys(today: today, calendar: thai) == 2)
        #expect(live.dayKey == 20280229 && live.occurredAt == instant)
        #expect(filled.dayKey == 20280215 && filled.occurredAt == nil)
        #expect(right.dayKey == 20280228)
        #expect(!context.hasChanges)
        #expect(try service.repairDayKeys(today: today, calendar: thai) == 0)
    }

    /// Exports written by an affected version, including the leap day it could only write as 1970.
    @Test func importsOfOldExportsAreRepaired() throws {
        for (version, expected) in [("0.6.12 (19)", Set([20261220, 20240229, 20261219])), ("0.7.0 (20)", [25691220, 19700101, 20261219])] {
        let json = """
        {"format":"since-export","formatVersion":"1.1","appVersion":"\(version)","exportedAt":"2026-12-20T10:00:00.000+07:00","projects":[
        {"id":"\(UUID())","name":"A","colorIndex":0,"sortIndex":0,"tracksTime":false,"isArchived":false,
        "createdAt":"2026-12-01T10:00:00.000+07:00","fields":[],"entries":[
        {"id":"\(UUID())","date":"2569-12-20","time":"2026-12-20T09:00:00.000+07:00","createdAt":"2026-12-20T09:00:00.000+07:00","values":[]},
        {"id":"\(UUID())","date":"1970-01-01","time":"2024-02-29T09:00:00.000+07:00","createdAt":"2024-02-29T09:00:00.000+07:00","values":[]},
        {"id":"\(UUID())","date":"2026-12-19","createdAt":"2026-12-20T09:00:00.000+07:00","values":[]}]}]}
        """
        guard case .since(let document) = try ImportSource.read(Data(json.utf8)) else { Issue.record("not an export"); return }
        let container = try Store.container(inMemory: true)
        try ImportService(context: container.mainContext).importArchive(document)
        #expect(Set(try container.mainContext.fetch(FetchDescriptor<Entry>()).map(\.dayKey)) == expected, "\(version)")
        }
    }
}
