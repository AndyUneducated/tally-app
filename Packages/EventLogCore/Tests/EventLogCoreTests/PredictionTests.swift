import Foundation
import Testing
@testable import EventLogCore

/// Interval prediction (spec 7.2): the median gap between distinct days with entries, from at
/// least five distinct days; the next day is the last day plus that gap (rounded).
struct PredictionTests {
    private func days(_ keys: [Int]) -> [LocalDay] { keys.map(day) }
    /// A today after every day these tests use.
    private let far = day(20991231)

    private func estimate(_ keys: [Int]) throws -> PredictionEstimate {
        guard case .estimate(let e) = IntervalPrediction.make(days: days(keys), today: far) else {
            Issue.record("expected an estimate for \(keys)")
            throw CancellationError()
        }
        return e
    }

    @Test func fewerThanFiveDistinctDaysIsNotEnoughData() {
        #expect(IntervalPrediction.make(days: [], today: far) == .notEnoughData(distinctDays: 0))
        // Five entries but only four distinct days.
        let four = days([20261101, 20261101, 20261105, 20261110, 20261115])
        #expect(IntervalPrediction.make(days: four, today: far) == .notEnoughData(distinctDays: 4))
        #expect(IntervalPrediction.minimumDays == 5)
    }

    @Test func fiveDistinctDaysGiveAnEstimateFromTheMedianGap() throws {
        // gaps 4, 2, 10, 3 -> sorted 2, 3, 4, 10 -> median 3.5 -> about 4 days.
        let e = try estimate([20261101, 20261105, 20261107, 20261117, 20261120])
        #expect(e.median == 3.5)
        #expect(e.usualDays == 4)
        #expect(e.lastDay == day(20261120))
        #expect(e.nextDay == day(20261124))
    }

    @Test func repeatsOnOneDayDoNotCreateZeroGaps() throws {
        // Distinct days 1, 8, 15, 22, 29 (weekly) with many repeats: median 7, not 0.
        let e = try estimate([20261101, 20261101, 20261108, 20261108, 20261108, 20261115, 20261122, 20261129, 20261129])
        #expect(e.median == 7)
        #expect(e.usualDays == 7)
        #expect(e.nextDay == day(20261206))
    }

    @Test func unsortedInputIsSortedFirst() throws {
        let e = try estimate([20261129, 20261101, 20261115, 20261108, 20261122])
        #expect(e.lastDay == day(20261129))
        #expect(e.median == 7)
    }

    @Test func theMedianResistsOneLongGap() throws {
        // gaps 2, 2, 2, 60, 2 -> median 2 (the mean would be 13.6).
        let e = try estimate([20260101, 20260103, 20260105, 20260107, 20260308, 20260310])
        #expect(e.median == 2)
        #expect(e.nextDay == day(20260312))
    }

    @Test func halfDayMediansRoundUp() throws {
        // gaps 1, 2, 1, 2 -> median 1.5 -> 2 days.
        let e = try estimate([20261101, 20261102, 20261104, 20261105, 20261107])
        #expect(e.median == 1.5)
        #expect(e.usualDays == 2)
    }

    @Test func nextDayCrossesMonthEnd() throws {
        let e = try estimate([20261001, 20261011, 20261021, 20261031, 20261110])   // every 10 days
        #expect(e.nextDay == day(20261120))
        let f = try estimate([20261006, 20261013, 20261020, 20261027, 20261103, 20261128])
        #expect(f.usualDays == 7)
        #expect(f.nextDay == day(20261205))
    }

    @Test func nextDayCrossesYearEndAndLeapDay() throws {
        let e = try estimate([20261130, 20261207, 20261214, 20261221, 20261228])
        #expect(e.nextDay == day(20270104))
    }

    @Test func nextDayOverALeapDay() throws {
        let e = try estimate([20280125, 20280201, 20280208, 20280215, 20280222])
        #expect(e.nextDay == day(20280229))
        let after = try estimate([20280201, 20280208, 20280215, 20280222, 20280229])
        #expect(after.nextDay == day(20280307))
    }

    @Test func daysAfterTodayAreLeftOut() throws {
        // Weekly up to 11-29, plus two entries dated in the future (moved there by hand).
        let keys = [20261101, 20261108, 20261115, 20261122, 20261129, 20261201, 20261231]
        guard case .estimate(let e) = IntervalPrediction.make(days: days(keys), today: day(20261130)) else {
            Issue.record("expected an estimate"); return
        }
        #expect(e.lastDay == day(20261129))
        #expect(e.median == 7)
        #expect(e.nextDay == day(20261206))
        // Today itself counts.
        #expect(IntervalPrediction.make(days: days([20261101, 20261108, 20261115, 20261122]), today: day(20261122))
                == .notEnoughData(distinctDays: 4))
        #expect(IntervalPrediction.make(days: days([20261101, 20261108, 20261115, 20261122, 20261129]), today: day(20261128))
                == .notEnoughData(distinctDays: 4))
    }

    @Test func overdueOnlyAfterTheNextDay() throws {
        let e = try estimate([20261101, 20261108, 20261115, 20261122, 20261129])
        #expect(!e.isOverdue(today: day(20261206)))
        #expect(e.isOverdue(today: day(20261207)))
        #expect(e.daysSinceLast(today: day(20261207)) == 8)
    }

    // MARK: Reminder time: 9:00 local on the next day

    private func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    private func iso(_ date: Date?) -> String? {
        date.map { ISO8601DateFormatter().string(from: $0) }
    }

    @Test func reminderIsAtNineInTheMorningLocalTime() {
        let shanghai = IntervalPrediction.reminderDate(on: day(20261205), calendar: calendar("Asia/Shanghai"))
        #expect(iso(shanghai) == "2026-12-05T01:00:00Z")
        let utc = IntervalPrediction.reminderDate(on: day(20270104), calendar: calendar("UTC"))
        #expect(iso(utc) == "2027-01-04T09:00:00Z")
    }

    @Test func reminderStaysAtNineOnDaylightSavingDays() {
        let ny = calendar("America/New_York")
        // 2026-03-08: clocks go forward at 2:00 -> 9:00 is EDT (UTC-4).
        #expect(iso(IntervalPrediction.reminderDate(on: day(20260308), calendar: ny)) == "2026-03-08T13:00:00Z")
        // The day before is still EST (UTC-5).
        #expect(iso(IntervalPrediction.reminderDate(on: day(20260307), calendar: ny)) == "2026-03-07T14:00:00Z")
        // 2026-11-01: clocks go back -> EST again.
        #expect(iso(IntervalPrediction.reminderDate(on: day(20261101), calendar: ny)) == "2026-11-01T14:00:00Z")
        let london = calendar("Europe/London")
        #expect(iso(IntervalPrediction.reminderDate(on: day(20260329), calendar: london)) == "2026-03-29T08:00:00Z")
    }
}
