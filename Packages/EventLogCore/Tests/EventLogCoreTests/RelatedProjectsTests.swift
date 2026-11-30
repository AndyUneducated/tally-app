import Foundation
import Testing
@testable import EventLogCore

/// Related projects (spec 7.2): P(B within N days after A) against the baseline P(B in any N-day
/// window), over the history both projects share.
struct RelatedProjectsTests {
    private let s = LocalDay(year: 2026, month: 1, day: 1).ordinal

    private func project(_ name: String, _ offsets: [Int]) -> RelatedInput {
        RelatedInput(id: UUID(), name: name, days: offsets.map { LocalDay(ordinal: s + $0) })
    }

    private var today: LocalDay { LocalDay(ordinal: s + 120) }

    /// A every ten days from day 5, B the day after each A, plus one early B on day 0.
    private func leaderAndFollower() -> (RelatedInput, RelatedInput) {
        let a = project("A", (0..<12).map { 10 * $0 + 5 })
        let b = project("B", [0] + (0..<12).map { 10 * $0 + 6 })
        return (a, b)
    }

    @Test func windowCountingAndBaselineForOneDay() throws {
        let (a, b) = leaderAndFollower()
        let p = try #require(RelatedProjects.pair(from: a, to: b, window: 1, today: today))
        // Shared history starts at the later first day (A's, day 5) and ends today (day 120).
        // Windows start on days 5 ... 119 (the window (t, t+1] must end by today): 115.
        #expect(p.windows == 115)
        #expect(p.windowsWithTarget == 12)   // days 6, 16, ..., 116
        #expect(p.anchors == 12)
        #expect(p.hits == 12)
        #expect(p.conditional == 1)
        #expect(abs(p.baseline - 12.0 / 115) < 1e-12)
        #expect(abs(p.lift - 115.0 / 12) < 1e-12)
    }

    @Test func twoDayWindows() throws {
        let (a, b) = leaderAndFollower()
        let p = try #require(RelatedProjects.pair(from: a, to: b, window: 2, today: today))
        #expect(p.windows == 114)            // starts 5 ... 118
        #expect(p.windowsWithTarget == 23)   // starts 5, then 14, 15, 24, 25, ..., 114, 115
        #expect(p.hits == 12 && p.anchors == 12)
        #expect(abs(p.lift - 114.0 / 23) < 1e-12)
    }

    @Test func theSameDayDoesNotCountAsAfter() throws {
        let a = project("A", (0..<12).map { 10 * $0 })
        let b = project("B", (0..<12).map { 10 * $0 })
        let p = try #require(RelatedProjects.pair(from: a, to: b, window: 3, today: today))
        #expect(p.hits == 0)
    }

    @Test func pairsAreDirectional() throws {
        let (a, b) = leaderAndFollower()
        let back = try #require(RelatedProjects.pair(from: b, to: a, window: 1, today: today))
        #expect(back.hits == 0)
        let result = RelatedProjects.analyze([a, b], window: 1, today: today)
        #expect(result.pairs.count == 1, "B -> A has no co-occurrence, so it is left out")
        #expect(result.pairs.first?.fromID == a.id)
        #expect(result.pairs.first?.toID == b.id)
        #expect(result.pairs.first?.fromName == "A")
    }

    @Test func alternatingProjectsAreRelatedBothWays() {
        let a = project("A", (0..<15).map { 4 * $0 })
        let b = project("B", (0..<15).map { 4 * $0 + 2 })
        let result = RelatedProjects.analyze([a, b], window: 2, today: LocalDay(ordinal: s + 62))
        #expect(result.pairs.count == 2)
        #expect(result.pairs.allSatisfy { $0.hits >= $0.anchors - 1 && $0.lift > 1.5 })
    }

    @Test func eachProjectNeedsTenDistinctDaysInTheSharedHistory() {
        let a = project("A", (0..<12).map { 10 * $0 + 5 })
        // Nine distinct days, many entries on each.
        let b = project("B", (0..<9).flatMap { (k: Int) -> [Int] in Array(repeating: 10 * k + 6, count: 3) })
        #expect(RelatedProjects.pair(from: a, to: b, window: 1, today: today) == nil)
        let result = RelatedProjects.analyze([a, b], window: 1, today: today)
        #expect(result.pairs.isEmpty)
        #expect(result.notEnoughData == [b.id])
        #expect(RelatedProjects.minimumDays == 10)
    }

    @Test func daysBeforeTheSharedHistoryDoNotCount() {
        // B has 12 days, but only 9 after A's first day.
        let a = project("A", (0..<10).map { 10 * $0 + 30 })
        let b = project("B", [1, 2, 3] + (0..<9).map { 10 * $0 + 31 })
        #expect(RelatedProjects.pair(from: a, to: b, window: 1, today: today) == nil)
        #expect(RelatedProjects.analyze([a, b], window: 1, today: today).notEnoughData.isEmpty,
                "both have ten days overall; only the pair lacks shared data")
    }

    @Test func minimumSupportIsThreeCoOccurrences() throws {
        let a = project("A", (0..<10).map { 10 * $0 + 10 })        // days 10 ... 100
        let rest = (0..<7).map { 10 * $0 + 105 }                    // B's other days, never right after an A
        let b3 = project("B", [0, 11, 21, 31] + rest)               // three A days followed by B
        let b2 = project("B", [0, 11, 21] + rest + [180])           // two
        let end = LocalDay(ordinal: s + 200)
        let three = RelatedProjects.analyze([a, b3], window: 1, today: end)
        #expect(three.pairs.first(where: { $0.fromID == a.id })?.hits == 3)
        let two = RelatedProjects.analyze([a, b2], window: 1, today: end)
        #expect(RelatedProjects.pair(from: a, to: b2, window: 1, today: end)?.hits == 2)
        #expect(!two.pairs.contains { $0.fromID == a.id }, "two co-occurrences are not enough")
        #expect(RelatedProjects.minimumSupport == 3)
    }

    @Test func rankedByLiftAndLimitedToTen() {
        // Twelve projects in turn (day d belongs to project d mod 12): within 3 days each is
        // followed by the next three, 36 pairs with lift 4.
        let all = (0..<12).map { i in project("P\(i)", (0..<150).filter { $0 % 12 == i }) }
        let result = RelatedProjects.analyze(all, window: 3, today: LocalDay(ordinal: s + 150))
        #expect(result.pairs.count == RelatedProjects.limit)
        #expect(RelatedProjects.limit == 10)
        #expect(result.pairs.allSatisfy { $0.lift > 3.5 })
        #expect(zip(result.pairs, result.pairs.dropFirst()).allSatisfy { $0.lift >= $1.lift })

        // A strong pair outranks a weak one.
        let (a, b) = leaderAndFollower()
        let c = project("C", (0..<40).map { 3 * $0 })
        let mixed = RelatedProjects.analyze([c, a, b], window: 1, today: today)
        #expect(mixed.pairs.first?.fromName == "A")
        #expect(mixed.pairs.first?.toName == "B")
        #expect(zip(mixed.pairs, mixed.pairs.dropFirst()).allSatisfy { $0.lift >= $1.lift })
    }

    @Test func pairsNoMoreLikelyThanUsualAreLeftOut() {
        // Six projects logged every day: every pair has lift 1.
        let all = (0..<6).map { project("P\($0)", Array(0..<60)) }
        let result = RelatedProjects.analyze(all, window: 1, today: LocalDay(ordinal: s + 60))
        #expect(result.pairs.isEmpty)
        #expect(RelatedProjects.pair(from: all[0], to: all[1], window: 1, today: LocalDay(ordinal: s + 60))
            .map { abs($0.lift - 1) < 1e-12 } == true)
        #expect(RelatedProjects.minimumLift == 1.1)
    }

    @Test func emptyAndSingleProjectGiveNothing() {
        #expect(RelatedProjects.analyze([], window: 1, today: today).pairs.isEmpty)
        #expect(RelatedProjects.analyze([], window: 1, today: today).notEnoughData.isEmpty)
        let lone = project("A", Array(0..<30))
        #expect(RelatedProjects.analyze([lone], window: 7, today: today).pairs.isEmpty)
        let empty = project("E", [])
        #expect(RelatedProjects.analyze([lone, empty], window: 1, today: today).notEnoughData == [empty.id])
    }

    @Test func daysAfterTodayAreIgnored() throws {
        let (a, b) = leaderAndFollower()
        var future = b
        future.days += [LocalDay(ordinal: s + 130), LocalDay(ordinal: s + 140)]
        #expect(RelatedProjects.pair(from: a, to: future, window: 1, today: today)
                == RelatedProjects.pair(from: a, to: b, window: 1, today: today).map { pair in
                    var p = pair
                    p.toID = future.id
                    return p
                })
    }

    @Test func theWindowsOnOffer() {
        #expect(RelatedProjects.windows == [1, 2, 3, 7])
    }
}
