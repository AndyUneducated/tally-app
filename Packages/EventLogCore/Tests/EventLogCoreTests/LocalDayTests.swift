import Testing
import Foundation
@testable import EventLogCore

@Test func keyRoundTrips() {
    let d = LocalDay(year: 2026, month: 11, day: 26)
    #expect(d.key == 20261126)
    #expect(LocalDay(key: 20261126) == d)
    #expect(LocalDay(key: 20261341) == nil)
}

@Test func keyRejectsNonexistentDates() {
    #expect(LocalDay(key: 20260231) == nil)
    #expect(LocalDay(key: 20270229) == nil)
}

@Test func daysAcrossYearAndLeapDay() {
    #expect(LocalDay(year: 2026, month: 12, day: 30).days(until: LocalDay(year: 2027, month: 1, day: 2)) == 3)
    #expect(LocalDay(year: 2028, month: 2, day: 28).days(until: LocalDay(year: 2028, month: 3, day: 1)) == 2)
    #expect(LocalDay(year: 2026, month: 11, day: 26).adding(days: -40) == LocalDay(year: 2026, month: 10, day: 17))
}

@Test func daysUnaffectedByDaylightSaving() {
    // 美国 2026-03-08 进入夏令时，当天只有 23 小时
    #expect(LocalDay(year: 2026, month: 3, day: 7).days(until: LocalDay(year: 2026, month: 3, day: 9)) == 2)
}

@Test func dayTakenInGivenTimeZone() {
    var beijing = Calendar(identifier: .gregorian); beijing.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    var newYork = Calendar(identifier: .gregorian); newYork.timeZone = TimeZone(identifier: "America/New_York")!
    let instant = ISO8601DateFormatter().date(from: "2026-11-26T15:30:00Z")!   // 北京 23:30
    #expect(LocalDay(date: instant, calendar: beijing) == LocalDay(year: 2026, month: 11, day: 26))
    #expect(LocalDay(date: instant, calendar: newYork) == LocalDay(year: 2026, month: 11, day: 26))
    let late = ISO8601DateFormatter().date(from: "2026-11-26T17:00:00Z")!      // 北京次日 01:00
    #expect(LocalDay(date: late, calendar: beijing) == LocalDay(year: 2026, month: 11, day: 27))
}

/// Days are Gregorian whatever calendar the device uses; only its time zone counts.
@Test(arguments: [Calendar.Identifier.buddhist, .japanese, .chinese, .hebrew, .islamicUmmAlQura, .persian, .republicOfChina])
func dayIsGregorianInEveryCalendar(_ identifier: Calendar.Identifier) throws {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
    for text in ["2026-12-25T18:00:00Z", "2028-02-28T18:00:00Z"] {   // the next day in Bangkok
        let instant = try #require(ISO8601DateFormatter().date(from: text))
        let day = LocalDay(date: instant, calendar: calendar)
        #expect(day.key == (text.hasPrefix("2026") ? 20261226 : 20280229))
        let noon = try #require(day.date(calendar: calendar))
        #expect(LocalDay(date: noon, calendar: calendar) == day)
        #expect(calendar.component(.hour, from: noon) == 12)
        #expect(IntervalPrediction.reminderDate(on: day, calendar: calendar)
            == noon.addingTimeInterval(-3 * 3600))
    }
}

@Test @MainActor func loggingMovingAndTimingUseGregorianDays() throws {
    var thai = Calendar(identifier: .buddhist)
    thai.timeZone = TimeZone(identifier: "Asia/Bangkok")!
    let container = try Store.container(inMemory: true)
    let project = try ProjectService(context: container.mainContext).createProject(name: "A")
    let service = EntryService(context: container.mainContext)
    let entry = try service.logNow(project, now: ISO8601DateFormatter().date(from: "2026-12-25T03:00:00Z")!, calendar: thai)
    #expect(entry.dayKey == 20261225)
    try service.setTime(of: entry, hour: 8, minute: 30, calendar: thai)
    #expect(entry.occurredAt == ISO8601DateFormatter().date(from: "2026-12-25T01:30:00Z"))
    try service.move(entry, to: LocalDay(year: 2028, month: 2, day: 29), calendar: thai)
    #expect(entry.dayKey == 20280229)
    #expect(entry.occurredAt == ISO8601DateFormatter().date(from: "2028-02-29T01:30:00Z"))
}
