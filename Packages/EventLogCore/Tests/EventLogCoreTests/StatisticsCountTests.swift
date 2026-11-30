import Testing
import Foundation
@testable import EventLogCore

// 2026-11-30 is a Monday; 2026-11-29 a Sunday.

@Test func dayOrdinalRoundTripsAndKnowsWeekdays() {
    #expect(day(19700101).ordinal == 0)
    #expect(day(19700101).weekday == 5)          // Thursday
    #expect(day(20261130).weekday == 2)          // Monday
    #expect(day(20261129).weekday == 1)          // Sunday
    #expect(day(20240229).adding(days: 1) == day(20240301))
    for key in [19691231, 20000229, 20240229, 20241231, 20250101, 21000301] {
        #expect(LocalDay(ordinal: day(key).ordinal) == day(key))
    }
    #expect(day(20240301).ordinal - day(20240228).ordinal == 2)
    #expect(day(20261130).startOfWeek(firstWeekday: 2) == day(20261130))
    #expect(day(20261130).startOfWeek(firstWeekday: 1) == day(20261129))
    #expect(day(20261129).startOfWeek(firstWeekday: 2) == day(20261123))
    #expect(day(20260115).addingMonths(-1) == day(20251201))
    #expect(day(20261130).startOfMonth == day(20261101))
}

@Test func periodCountsRespectWeekStartMonthAndYearEdges() {
    let keys = [20261130, 20261129, 20261101, 20261031, 20260101, 20251231]
    let monday = stats(entries(keys), firstWeekday: 2)
    #expect(monday.thisWeek == 1)        // Sunday 29th belongs to the previous week
    #expect(monday.thisMonth == 3)       // 30, 29, 1 — not Oct 31
    #expect(monday.thisYear == 5)        // not 2025-12-31
    let sunday = stats(entries(keys), firstWeekday: 1)
    #expect(sunday.thisWeek == 2)        // the week starts on Sunday 29th
}

@Test func leapDayCountsInFebruary() {
    let s = stats(entries([20240229, 20240228, 20240301]), today: 20240301)
    let feb = s.monthly.first { $0.start == day(20240201) }
    #expect(feb?.count == 2)
    #expect(s.monthly.last == CountBucket(start: day(20240301), count: 1))
    #expect(s.intervals.shortest == 1 && s.intervals.longest == 1)
}

@Test func trendsCoverTwelveBucketsEndingNow() {
    let s = stats(entries([20261130, 20261123, 20261122, 20251215, 20251130]), firstWeekday: 2)
    #expect(s.weekly.count == 12)
    #expect(s.weekly.last == CountBucket(start: day(20261130), count: 1))
    #expect(s.weekly[10] == CountBucket(start: day(20261123), count: 1))
    #expect(s.weekly[9] == CountBucket(start: day(20261116), count: 1))   // Sunday 22nd
    #expect(s.weekly.first?.start == day(20260914))
    #expect(s.monthly.count == 12)
    #expect(s.monthly.first == CountBucket(start: day(20251201), count: 1))   // across the year; Nov 2025 is out
    #expect(s.monthly.last == CountBucket(start: day(20261101), count: 3))
}

@Test func heatmapCoversTwentySixWeeksFromAWeekStart() {
    let s = stats(entries([20261130, 20261130, 20261130, 20261102, 20260601, 20260525]), firstWeekday: 2)
    let map = s.heatmap
    #expect(map.start == day(20261130).adding(days: -25 * 7))
    #expect(map.start.weekday == 2)
    #expect(map.end == day(20261130))
    #expect(map.counts.count == 25 * 7 + 1)
    #expect(map.count(on: day(20261130)) == 3)
    #expect(map.count(on: day(20261102)) == 1)
    #expect(map.count(on: day(20261101)) == 0)
    #expect(map.count(on: day(20260525)) == 0)    // before the start
    #expect(map.maxCount == 3)
    let sundayStart = stats(entries([20261130]), firstWeekday: 1).heatmap
    #expect(sundayStart.start.weekday == 1)
}

@Test func weekdayDistributionFollowsFirstWeekday() {
    // Sun 29, Mon 30, Mon 23, Sat 28
    let keys = [20261129, 20261130, 20261123, 20261128]
    let monday = stats(entries(keys), firstWeekday: 2).weekdays
    #expect(monday.map(\.weekday) == [2, 3, 4, 5, 6, 7, 1])
    #expect(monday.map(\.count) == [2, 0, 0, 0, 0, 1, 1])
    let sunday = stats(entries(keys), firstWeekday: 1).weekdays
    #expect(sunday.map(\.weekday) == [1, 2, 3, 4, 5, 6, 7])
    #expect(sunday.map(\.count) == [1, 2, 0, 0, 0, 0, 1])
}

@Test func hoursOnlyWhenTheProjectTracksTime() {
    let list = [entry(20261130, hour: 8), entry(20261129, hour: 8), entry(20261128, hour: 23), entry(20261127)]
    #expect(stats(list).hours == nil)
    let hours = stats(list, tracksTime: true).hours
    #expect(hours?.count == 24)
    #expect(hours?[8] == 2)
    #expect(hours?[23] == 1)
    #expect(hours?.reduce(0, +) == 3)     // the entry without a time is left out
}

@Test func totalsAndFrequency() {
    // 28 days from Nov 3 to Nov 30 inclusive = 4 weeks.
    let s = stats(entries([20261103, 20261110, 20261117, 20261124, 20261130, 20261130]))
    #expect(s.totalEntries == 6)
    #expect(s.firstDay == day(20261103))
    #expect(s.lastDay == day(20261130))
    #expect(s.perWeek == 1.5)
    #expect(s.perMonth == 6)                // 28 days is under a month: counts as one
}

@Test func frequencyNeverExceedsTheCountForAShortHistory() {
    let s = stats(entries([20261130, 20261130]))
    #expect(s.perWeek == 2)       // at least one week
    #expect(s.perMonth == 2)      // at least one month
}

@Test func emptyProject() {
    let s = stats([])
    #expect(s.totalEntries == 0)
    #expect(s.firstDay == nil && s.lastDay == nil)
    #expect(s.perWeek == nil && s.perMonth == nil)
    #expect(s.thisWeek == 0 && s.thisMonth == 0 && s.thisYear == 0)
    #expect(s.intervals.sinceLast == nil)
    #expect(!s.intervals.hasEnoughData)
    #expect(s.weekly.allSatisfy { $0.count == 0 } && s.weekly.count == 12)
    #expect(s.heatmap.maxCount == 0)
    #expect(s.weekdays.allSatisfy { $0.count == 0 })
    #expect(s.fields.isEmpty && s.comparisons.isEmpty)
}

@Test func entryAfterTodayCountsAsToday() {
    // Logged, then the device moved west across the date line: the day is "tomorrow".
    let s = stats(entries([20261201]))
    #expect(s.lastDay == day(20261130))
    #expect(s.intervals.sinceLast == 0)
    #expect(s.thisWeek == 1)
    #expect(s.heatmap.count(on: day(20261130)) == 1)
}

@Test func monthlyFrequencyOverALongerSpan() {
    // Aug 1 ... Nov 30 inclusive = 122 days.
    let s = stats(entries([20260801, 20261130]))
    #expect(abs((s.perMonth ?? 0) - 2 / (122 / (365.25 / 12))) < 1e-9)
    #expect(abs((s.perWeek ?? 0) - 2 / (122.0 / 7)) < 1e-9)
}
