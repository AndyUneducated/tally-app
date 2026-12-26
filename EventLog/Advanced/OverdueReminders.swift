import EventLogCore
import Foundation
import SwiftData
import UserNotifications

/// Where overdue reminders go. The real one is the notification center; tests and UI tests use
/// `RecordingNotificationScheduler`, so no permission prompt ever appears in an automated run.
@MainActor
protocol NotificationScheduling: AnyObject {
    /// Makes the pending overdue reminders exactly `reminders`.
    func replaceOverdueReminders(with reminders: [OverdueReminder])
    /// Asks for permission (the system prompt shows once). True when notifications may show.
    func requestAuthorization() async -> Bool
    /// The user has turned notifications off for the app, so no reminder can show.
    func isDenied() async -> Bool
}

@MainActor
final class UserNotificationScheduler: NotificationScheduling {
    private let center: any OverdueNotificationCenter
    private var work: Task<Void, Never>?

    init(center: any OverdueNotificationCenter = SystemNotificationCenter()) {
        self.center = center
    }

    /// One async step per call (stale removed, then the plan added), each waiting for the one
    /// before: a slow removal from an earlier sync can never remove what a later sync added.
    func replaceOverdueReminders(with reminders: [OverdueReminder]) {
        let previous = work
        let center = center
        work = Task {
            await previous?.value
            await OverdueNotifications.apply(reminders, to: center)
        }
    }

    /// Tests: returns once every replacement asked for so far has reached the center.
    func waitUntilIdle() async { await work?.value }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

/// Tests and UI tests: remembers the last plan, never touches the notification center.
@MainActor
final class RecordingNotificationScheduler: NotificationScheduling {
    private(set) var pending: [OverdueReminder] = []
    private(set) var authorizationRequests = 0
    var denied = false

    func replaceOverdueReminders(with reminders: [OverdueReminder]) { pending = reminders }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return !denied
    }

    func isDenied() async -> Bool { denied }
}

/// Shows an overdue reminder that arrives while the app is open; the system drops it otherwise.
final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotifications()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

/// Re-plans the overdue reminders from the store (spec 7.2). Called whenever entries or projects
/// change, when a switch changes and when the app becomes active; a deleted, archived or
/// switched-off project simply drops out of the plan, which cancels its reminder.
@MainActor
final class ReminderSync {
    let scheduler: NotificationScheduling
    private let context: ModelContext
    private let features: @MainActor () -> AdvancedFeatures

    init(context: ModelContext, scheduler: NotificationScheduling, features: @escaping @MainActor () -> AdvancedFeatures) {
        self.context = context
        self.scheduler = scheduler
        self.features = features
    }

    static func defaultScheduler() -> NotificationScheduling {
        AppEnvironment.isTesting ? RecordingNotificationScheduler() : UserNotificationScheduler()
    }

    func sync(now: Date = .now) {
        let features = features()
        guard features.prediction else {
            scheduler.replaceOverdueReminders(with: [])
            return
        }
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        let candidates = projects.filter { $0.remindsWhenOverdue && $0.predictsNext && !$0.isArchived }.map {
            ReminderCandidate(id: $0.id, name: $0.name, isArchived: $0.isArchived, predictsNext: $0.predictsNext,
                              remindsWhenOverdue: $0.remindsWhenOverdue, days: ($0.entries ?? []).map(\.day))
        }
        scheduler.replaceOverdueReminders(with: OverdueReminderPlan.plan(candidates, features: features, now: now))
    }
}
