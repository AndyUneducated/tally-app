import EventLogCore
import Foundation
import SwiftData
import UserNotifications

// Compiled into both the app and the widget extension: a log from Siri or the widget re-plans
// its project's overdue reminder at once (`LogEntryIntent`), without waiting for the app.

enum AppEnvironment {
    /// Unit tests (the app is their host) or UI tests (`-inMemoryStore`): no real settings, no
    /// notification prompts, no real notification center.
    static let isTesting: Bool = {
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] != nil || info.arguments.contains("-inMemoryStore")
    }()

    /// Where the advanced switches live: the App Group suite (shared by the app and the widget);
    /// a volatile suite (emptied once per launch) under tests and UI tests.
    @MainActor static let advancedDefaults: UserDefaults = {
        if isTesting {
            let name = "dev.tallyapp.tests.advanced"
            let suite = UserDefaults(suiteName: name)!
            suite.removePersistentDomain(forName: name)
            return suite
        }
        return UserDefaults(suiteName: Store.appGroupID) ?? .standard
    }()
}

/// The part of the notification center the overdue reminders use. Calls reach the center in the
/// order they are made; tests use `MemoryNotificationCenter`.
@MainActor
protocol OverdueNotificationCenter: AnyObject {
    func pendingIdentifiers() async -> [String]
    func removePending(_ identifiers: [String])
    /// The same identifier replaces a pending request.
    func add(_ request: UNNotificationRequest)
}

@MainActor
final class SystemNotificationCenter: OverdueNotificationCenter {
    private let center = UNUserNotificationCenter.current()

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func removePending(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) {
        center.add(request, withCompletionHandler: nil)
    }
}

/// Tests and UI tests: pending requests in memory, never the real center.
@MainActor
final class MemoryNotificationCenter: OverdueNotificationCenter {
    private(set) var requests: [String: UNNotificationRequest] = [:]

    var identifiers: Set<String> { Set(requests.keys) }

    func pendingIdentifiers() async -> [String] {
        // A real center answers later: let other work run in between, as it would.
        await Task.yield()
        return Array(requests.keys)
    }

    func removePending(_ identifiers: [String]) {
        for id in identifiers { requests[id] = nil }
    }

    func add(_ request: UNNotificationRequest) {
        requests[request.identifier] = request
    }
}

@MainActor
enum OverdueNotifications {
    /// Where a log from Siri or the widget re-plans; tests replace it.
    static var center: any OverdueNotificationCenter =
        AppEnvironment.isTesting ? MemoryNotificationCenter() : SystemNotificationCenter()
    /// The switches as the intent reads them; tests replace it.
    static var features: () -> AdvancedFeatures = { AdvancedFeatures(defaults: AppEnvironment.advancedDefaults) }

    /// A one-shot request at the reminder's fire date (local wall-clock time).
    static func request(for reminder: OverdueReminder, calendar: Calendar = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.body = body(for: reminder)
        content.sound = .default
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger)
    }

    /// "It's been about 7 days since Haircut." / "距上次理发大约已经 7 天了。"
    static func body(for reminder: OverdueReminder) -> String {
        String(localized: "reminder.body \(String(localized: "reminder.days \(reminder.days)")) \(reminder.projectName)")
    }

    /// Makes the pending overdue reminders exactly `reminders`: stale ones are removed first,
    /// then every wanted one is added (replacing its earlier version).
    static func apply(_ reminders: [OverdueReminder], to center: any OverdueNotificationCenter) async {
        let wanted = Set(reminders.map(\.identifier))
        let stale = await center.pendingIdentifiers()
            .filter { $0.hasPrefix(OverdueReminderPlan.identifierPrefix) && !wanted.contains($0) }
        center.removePending(stale)
        for reminder in reminders { center.add(request(for: reminder)) }
    }

    /// After a log outside the app: the project's pending reminder goes (it was planned from the
    /// old last entry), and the one the plan now asks for, if any, takes its place.
    static func replan(projectID: UUID, in context: ModelContext, now: Date = .now) {
        let center = center
        center.removePending([OverdueReminderPlan.identifierPrefix + projectID.uuidString])
        guard let project = try? context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })).first
        else { return }
        let candidate = ReminderCandidate(
            id: project.id, name: project.name, isArchived: project.isArchived, predictsNext: project.predictsNext,
            remindsWhenOverdue: project.remindsWhenOverdue, days: (project.entries ?? []).map(\.day))
        for reminder in OverdueReminderPlan.plan([candidate], features: features(), now: now) {
            center.add(request(for: reminder))
        }
    }
}
