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
