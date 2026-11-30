import Foundation
import SwiftData
import Testing
@testable import EventLogCore

@MainActor private func makeProjects(_ names: [String]) throws -> (ProjectService, [Project]) {
    let service = ProjectService(context: ModelContext(try Store.container(inMemory: true)))
    return (service, try names.map { try service.createProject(name: $0) })
}

@Test @MainActor func singleWidgetUsesTheConfiguredProject() throws {
    let (_, all) = try makeProjects(["A", "B", "C"])
    #expect(WidgetSelection.project(preferred: all[1].id, among: all) === all[1])
}

@Test @MainActor func singleWidgetFallsBackToFirstActiveWhenMissingOrArchived() throws {
    let (service, all) = try makeProjects(["A", "B"])
    #expect(WidgetSelection.project(preferred: nil, among: all) === all[0])
    #expect(WidgetSelection.project(preferred: UUID(), among: all) === all[0])
    try service.setArchived(all[1], true)
    let active = try service.activeProjects()
    #expect(WidgetSelection.project(preferred: all[1].id, among: active) === all[0])
    #expect(WidgetSelection.project(preferred: nil, among: []) == nil)
}

@Test @MainActor func mediumDefaultsToFirstFourActive() throws {
    let (_, all) = try makeProjects(["A", "B", "C", "D", "E"])
    #expect(WidgetSelection.projects(preferred: [], among: all).map(\.name) == ["A", "B", "C", "D"])
}

@Test @MainActor func mediumKeepsConfiguredOrderDedupesAndCapsAtFour() throws {
    let (_, all) = try makeProjects(["A", "B", "C", "D", "E", "F"])
    let ids = [all[4], all[0], all[4], all[2], all[1], all[3]].map(\.id)
    #expect(WidgetSelection.projects(preferred: ids, among: all).map(\.name) == ["E", "A", "C", "B"])
}

@Test @MainActor func mediumDropsArchivedChoicesAndFallsBackWhenNoneRemain() throws {
    let (service, all) = try makeProjects(["A", "B", "C"])
    try service.setArchived(all[1], true)
    let active = try service.activeProjects()
    #expect(WidgetSelection.projects(preferred: [all[1].id, all[2].id], among: active).map(\.name) == ["C"])
    #expect(WidgetSelection.projects(preferred: [all[1].id, UUID()], among: active).map(\.name) == ["A", "C"])
}

@Test func nextMidnightIsTheStartOfTomorrowInTheCalendarsZone() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 59, second: 30))!
    let midnight = WidgetSelection.nextMidnight(after: now, calendar: calendar)
    #expect(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: midnight)
        == DateComponents(year: 2026, month: 12, day: 1, hour: 0, minute: 0))
    #expect(WidgetSelection.nextMidnight(after: midnight, calendar: calendar).timeIntervalSince(midnight) == 86_400)
}

@Test func nextMidnightAcrossDaylightSavingIsStillMidnight() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
    let midnight = WidgetSelection.nextMidnight(after: now, calendar: calendar)
    #expect(calendar.dateComponents([.day, .hour], from: midnight) == DateComponents(day: 2, hour: 0))
}

@Test func timelineHasNowThenNextMidnight() {
    let calendar = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let dates = WidgetSelection.timelineDates(now: now, calendar: calendar)
    #expect(dates.count == 2)
    #expect(dates[0] == now)
    #expect(dates[1] > now && dates[1].timeIntervalSince(now) <= 86_400 + 3600)
    #expect(dates[1] == calendar.startOfDay(for: dates[1]))
}
