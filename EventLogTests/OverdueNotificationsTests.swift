import Foundation
import SwiftData
import Testing
import UserNotifications
import EventLogCore
@testable import EventLog

/// What reaches the notification center: replacements in the order they were asked for, and a
/// log from Siri or the widget re-planning its project at once. Never the real center.
@MainActor @Suite(.serialized)
struct OverdueNotificationsTests {
    private func reminder(_ name: String, days: Int = 7) -> OverdueReminder {
        OverdueReminder(projectID: UUID(), projectName: name, days: days, fireDate: .now.addingTimeInterval(86_400))
    }

    /// 0.6 item 3: a quick second sync must not lose the reminder the first one did not know.
    @Test func quickReplacementsEndWithTheLatestPlan() async {
        let center = MemoryNotificationCenter()
        let scheduler = UserNotificationScheduler(center: center)
        let a = reminder("A"), b = reminder("B")
        scheduler.replaceOverdueReminders(with: [a])
        scheduler.replaceOverdueReminders(with: [a, b])
        await scheduler.waitUntilIdle()
        #expect(center.identifiers == [a.identifier, b.identifier])

        scheduler.replaceOverdueReminders(with: [b])
        scheduler.replaceOverdueReminders(with: [])
        scheduler.replaceOverdueReminders(with: [a])
        await scheduler.waitUntilIdle()
        #expect(center.identifiers == [a.identifier])
    }

    @Test func replacingLeavesOtherNotificationsAlone() async {
        let center = MemoryNotificationCenter()
        let other = UNNotificationRequest(identifier: "something-else", content: UNMutableNotificationContent(), trigger: nil)
        center.add(other)
        let scheduler = UserNotificationScheduler(center: center)
        scheduler.replaceOverdueReminders(with: [])
        await scheduler.waitUntilIdle()
        #expect(center.identifiers == ["something-else"])
    }

    // MARK: A log outside the app (0.6 item 4)

    /// A weekly project that predicts and reminds, with a reminder pending from before the log.
    private func weeklyProject() throws -> (ModelContainer, Project, MemoryNotificationCenter) {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let project = try ProjectService(context: context).createProject(name: "Haircut")
        project.predictsNext = true
        project.remindsWhenOverdue = true
        try context.save()
        let today = LocalDay.today()
        for weeks in 1...5 {
            try EntryService(context: context).logPast(project, on: LocalDay(ordinal: today.ordinal - 7 * weeks))
        }
        let center = MemoryNotificationCenter()
        let stale = OverdueReminder(projectID: project.id, projectName: project.name, days: 7, fireDate: .now.addingTimeInterval(3_600))
        center.add(OverdueNotifications.request(for: stale))
        return (container, project, center)
    }

    private func install(_ container: ModelContainer, _ center: MemoryNotificationCenter, features: AdvancedFeatures) -> () -> Void {
        let oldCenter = OverdueNotifications.center
        let oldFeatures = OverdueNotifications.features
        SharedStore.install(container)
        OverdueNotifications.center = center
        OverdueNotifications.features = { features }
        return {
            SharedStore.install(nil)
            OverdueNotifications.center = oldCenter
            OverdueNotifications.features = oldFeatures
        }
    }

    @Test func aLogFromSiriOrTheWidgetMovesThePendingReminder() async throws {
        let (container, project, center) = try weeklyProject()
        let restore = install(container, center, features: AdvancedFeatures(prediction: true))
        defer { restore() }

        _ = try await LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)).perform()

        let id = OverdueReminderPlan.identifierPrefix + project.id.uuidString
        let request = try #require(center.requests[id])
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        let next = LocalDay(ordinal: LocalDay.today().ordinal + 7)
        #expect(trigger.dateComponents.year == next.year && trigger.dateComponents.month == next.month
                && trigger.dateComponents.day == next.day && trigger.dateComponents.hour == 9)
        #expect(center.identifiers == [id])
    }

    @Test func aLogWithTheSwitchOffOnlyRemovesThePendingReminder() async throws {
        let (container, project, center) = try weeklyProject()
        let restore = install(container, center, features: .off)
        defer { restore() }

        _ = try await LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)).perform()

        #expect(center.identifiers.isEmpty)
        #expect(project.entries?.count == 6)
    }
}
