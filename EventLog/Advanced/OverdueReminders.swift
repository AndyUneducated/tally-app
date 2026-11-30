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
}

@MainActor
final class UserNotificationScheduler: NotificationScheduling {
    private let center = UNUserNotificationCenter.current()

    func replaceOverdueReminders(with reminders: [OverdueReminder]) {
        let wanted = Set(reminders.map(\.identifier))
        let center = center
        Task {
            let stale = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(OverdueReminderPlan.identifierPrefix) && !wanted.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.body = Self.body(for: reminder)
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            // The same identifier replaces a pending request.
            center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// "It's been about 7 days since Haircut." / "距上次理发大约已经 7 天了。"
    static func body(for reminder: OverdueReminder) -> String {
        String(localized: "reminder.body \(String(localized: "reminder.days \(reminder.days)")) \(reminder.projectName)")
    }
}

/// Tests and UI tests: remembers the last plan, never touches the notification center.
@MainActor
final class RecordingNotificationScheduler: NotificationScheduling {
    private(set) var pending: [OverdueReminder] = []
    private(set) var authorizationRequests = 0

    func replaceOverdueReminders(with reminders: [OverdueReminder]) { pending = reminders }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return true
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
