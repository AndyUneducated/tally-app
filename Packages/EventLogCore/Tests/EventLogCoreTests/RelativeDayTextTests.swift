import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private func summary(loggedDaysAgo offsets: [Int], today: LocalDay) throws -> ProjectSummary {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let project = Project(); ctx.insert(project)
    let service = EntryService(context: ctx)
    for offset in offsets { try service.logPast(project, on: today.adding(days: -offset)) }
    return ProjectSummary(project: project, today: today)
}

private let today = LocalDay(year: 2026, month: 11, day: 26)

@Test @MainActor func relativeDayNeverLogged() throws {
    #expect(RelativeDay(summary: try summary(loggedDaysAgo: [], today: today)) == .never)
}

@Test @MainActor func relativeDayLoggedTwiceToday() throws {
    #expect(RelativeDay(summary: try summary(loggedDaysAgo: [0, 0, 5], today: today)) == .today(count: 2))
}

@Test @MainActor func relativeDayLoggedOnceToday() throws {
    #expect(RelativeDay(summary: try summary(loggedDaysAgo: [0], today: today)) == .today(count: 1))
}

@Test @MainActor func relativeDayThreeDaysAgo() throws {
    #expect(RelativeDay(summary: try summary(loggedDaysAgo: [3, 9], today: today)) == .daysAgo(3))
}

@Test @MainActor func relativeDayYesterdayIsOneDayAgo() throws {
    #expect(RelativeDay(summary: try summary(loggedDaysAgo: [1], today: today)) == .daysAgo(1))
}
