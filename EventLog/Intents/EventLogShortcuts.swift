import AppIntents

struct EventLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogEntryIntent(),
            phrases: [
                // Parameterless phrases: Siri starts the action and asks which project.
                "Log in \(.applicationName)",
                "Log an entry in \(.applicationName)",
                "Log \(\.$project) in \(.applicationName)",
            ],
            shortTitle: "Log entry",
            systemImageName: "plus.circle")
    }
}
