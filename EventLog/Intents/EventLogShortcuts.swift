import AppIntents

struct EventLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogEntryIntent(),
            phrases: ["Log \(\.$project) in \(.applicationName)"],
            shortTitle: "Log Entry",
            systemImageName: "plus.circle")
    }
}
