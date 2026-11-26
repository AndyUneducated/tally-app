import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private func makeProject() throws -> (Project, EntryService) {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let p = Project(); ctx.insert(p)
    return (p, EntryService(context: ctx))
}

@Test @MainActor func summaryForProjectLoggedTwiceToday() throws {
    let (p, service) = try makeProject()
    let today = LocalDay(year: 2026, month: 11, day: 26)
    try service.logPast(p, on: today)
    try service.logPast(p, on: today)
    try service.logPast(p, on: LocalDay(year: 2026, month: 11, day: 23))
    let s = ProjectSummary(project: p, today: today)
    #expect(s.lastDay == today)
    #expect(s.todayCount == 2)
    #expect(s.daysSinceLast == 0)
    #expect(s.lastSevenDays == [false, false, false, true, false, false, true])
}

@Test @MainActor func summaryForNeverLoggedProject() throws {
    let (p, _) = try makeProject()
    let s = ProjectSummary(project: p, today: LocalDay(year: 2026, month: 11, day: 26))
    #expect(s.lastDay == nil)
    #expect(s.daysSinceLast == nil)
    #expect(s.todayCount == 0)
    #expect(s.lastSevenDays == Array(repeating: false, count: 7))
}

@Test @MainActor func summaryFortyDaysAgo() throws {
    let (p, service) = try makeProject()
    let today = LocalDay(year: 2026, month: 11, day: 26)
    try service.logPast(p, on: today.adding(days: -40))
    let s = ProjectSummary(project: p, today: today)
    #expect(s.daysSinceLast == 40)
    #expect(s.lastDay == LocalDay(year: 2026, month: 10, day: 17))
    #expect(s.todayCount == 0)
    #expect(s.lastSevenDays == Array(repeating: false, count: 7))
}
