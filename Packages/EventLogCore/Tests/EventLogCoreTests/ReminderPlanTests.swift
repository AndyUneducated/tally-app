import Foundation
import Testing
@testable import EventLogCore

/// Which overdue reminders exist: one per project that predicts and reminds, while the global
/// switch is on, at 9:00 on the predicted day, only when that is still ahead.
struct ReminderPlanTests {
    private let shanghai: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()
    private let on = AdvancedFeatures(preciseTime: false, prediction: true, relatedProjects: false)
    /// 2026-11-30 12:00 Shanghai.
    private let now = Date(timeIntervalSince1970: 1_796_011_200)
    private let weekly = [20261101, 20261108, 20261115, 20261122, 20261129].map(day)

    private func candidate(
        _ name: String = "Haircut", days: [LocalDay]? = nil, archived: Bool = false, predicts: Bool = true, reminds: Bool = true
    ) -> ReminderCandidate {
        ReminderCandidate(id: UUID(), name: name, isArchived: archived, predictsNext: predicts,
                          remindsWhenOverdue: reminds, days: days ?? weekly)
    }

    @Test func aWeeklyProjectGetsOneReminderAtNineOnTheNextDay() throws {
        let c = candidate()
        let plan = OverdueReminderPlan.plan([c], features: on, now: now, calendar: shanghai)
        let r = try #require(plan.first)
        #expect(plan.count == 1)
        #expect(r.projectID == c.id)
        #expect(r.identifier == "overdue-\(c.id.uuidString)")
        #expect(r.projectName == "Haircut")
        #expect(r.days == 7)
        #expect(ISO8601DateFormatter().string(from: r.fireDate) == "2026-12-06T01:00:00Z")   // 09:00 +08:00
    }

    @Test func nothingWhileTheGlobalSwitchIsOff() {
        #expect(OverdueReminderPlan.plan([candidate()], features: .off, now: now, calendar: shanghai).isEmpty)
    }

    @Test func nothingForArchivedOrNotOptedInProjects() {
        let plan = OverdueReminderPlan.plan(
            [candidate(archived: true), candidate(predicts: false), candidate(reminds: false)],
            features: on, now: now, calendar: shanghai)
        #expect(plan.isEmpty)
    }

    @Test func nothingWithoutEnoughData() {
        let few = Array(weekly.prefix(4))
        #expect(OverdueReminderPlan.plan([candidate(days: few)], features: on, now: now, calendar: shanghai).isEmpty)
    }

    @Test func aPassedMorningWhileStillOverdueGetsTheNextMorningOnce() throws {
        // Last 2026-11-22, weekly -> 2026-11-29 09:00, before `now`: the next 9:00 instead,
        // saying how long it will have been by then.
        let old = [20261025, 20261101, 20261108, 20261115, 20261122].map(day)
        let r = try #require(OverdueReminderPlan.plan([candidate(days: old)], features: on, now: now, calendar: shanghai).first)
        #expect(ISO8601DateFormatter().string(from: r.fireDate) == "2026-12-01T01:00:00Z")
        #expect(r.days == 9)
        // Due today at 09:00 but it is noon already: tomorrow at 9:00.
        let dueToday = [20261026, 20261102, 20261109, 20261116, 20261123].map(day)
        let t = try #require(OverdueReminderPlan.plan([candidate(days: dueToday)], features: on, now: now, calendar: shanghai).first)
        #expect(ISO8601DateFormatter().string(from: t.fireDate) == "2026-12-01T01:00:00Z")
        #expect(t.days == 8)
    }

    @Test func beforeNineOnThePassedDayTheReminderIsThatMorning() throws {
        // 2026-11-30 07:00 Shanghai, due 11-29: today's 9:00 is still ahead.
        let early = Date(timeIntervalSince1970: 1_795_993_200)
        let old = [20261025, 20261101, 20261108, 20261115, 20261122].map(day)
        let r = try #require(OverdueReminderPlan.plan([candidate(days: old)], features: on, now: early, calendar: shanghai).first)
        #expect(ISO8601DateFormatter().string(from: r.fireDate) == "2026-11-30T01:00:00Z")
        #expect(r.days == 8)
    }

    @Test func futureDatedEntriesDoNotPushTheReminderAway() throws {
        // Weekly through 11-29 plus an entry dated 12-20: the plan reads up to today only.
        let days = weekly + [day(20261220)]
        let r = try #require(OverdueReminderPlan.plan([candidate(days: days)], features: on, now: now, calendar: shanghai).first)
        #expect(ISO8601DateFormatter().string(from: r.fireDate) == "2026-12-06T01:00:00Z")
    }

    @Test func dueTomorrowMorningIsKept() throws {
        let dueTomorrow = [20261027, 20261103, 20261110, 20261117, 20261124].map(day)
        let r = try #require(OverdueReminderPlan.plan([candidate(days: dueTomorrow)], features: on, now: now, calendar: shanghai).first)
        #expect(ISO8601DateFormatter().string(from: r.fireDate) == "2026-12-01T01:00:00Z")
    }

    @Test func severalProjectsAreOrderedByFireDate() {
        let soon = candidate("Soon", days: [20261027, 20261103, 20261110, 20261117, 20261124].map(day))
        let later = candidate("Later")
        let plan = OverdueReminderPlan.plan([later, soon], features: on, now: now, calendar: shanghai)
        #expect(plan.map(\.projectName) == ["Soon", "Later"])
        #expect(Set(plan.map(\.identifier)).count == 2)
    }
}
