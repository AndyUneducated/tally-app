import Testing
import Foundation
@testable import EventLogCore

@Test func intervalsUseDistinctDaysSoSameDayRepeatsAddNoZeroGap() {
    // Nov 1 three times, Nov 4, Nov 10: distinct days 1, 4, 10 -> gaps 3, 6.
    let s = stats(entries([20261101, 20261101, 20261101, 20261104, 20261110]), today: 20261115)
    let i = s.intervals
    #expect(i.distinctDays == 3)
    #expect(i.sinceLast == 5)
    #expect(i.average == 4.5)
    #expect(i.median == 4.5)        // even number of gaps: mean of the middle two
    #expect(i.shortest == 3)
    #expect(i.longest == 6)
    #expect(i.hasEnoughData)
}

@Test func medianOfAnOddNumberOfGapsIsTheMiddleOne() {
    // gaps 1, 10, 2 -> sorted 1, 2, 10 -> median 2
    let s = stats(entries([20261101, 20261102, 20261112, 20261114]), today: 20261114)
    #expect(s.intervals.median == 2)
    #expect(s.intervals.average == 13.0 / 3)
    #expect(s.intervals.shortest == 1)
    #expect(s.intervals.longest == 10)
    #expect(s.intervals.sinceLast == 0)
}

@Test func singleEntryHasSinceLastButNotEnoughDataForIntervals() {
    let s = stats(entries([20261120]))
    #expect(s.totalEntries == 1)
    #expect(s.intervals.sinceLast == 10)
    #expect(s.intervals.distinctDays == 1)
    #expect(!s.intervals.hasEnoughData)
    #expect(s.intervals.average == nil && s.intervals.median == nil)
    #expect(s.intervals.shortest == nil && s.intervals.longest == nil)
}

@Test func repeatsOnOneDayAreStillNotEnoughData() {
    let s = stats(entries([20261130, 20261130, 20261130]))
    #expect(s.intervals.distinctDays == 1)
    #expect(!s.intervals.hasEnoughData)
    #expect(s.intervals.average == nil)
}

@Test func intervalsAcrossTheYearAndALeapDay() {
    let s = stats(entries([20231231, 20240101, 20240229, 20240301]), today: 20240301)
    // gaps 1, 59, 1
    #expect(s.intervals.shortest == 1)
    #expect(s.intervals.longest == 59)
    #expect(s.intervals.median == 1)
}
