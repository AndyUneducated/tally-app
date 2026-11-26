import SwiftUI
import SwiftData
import AppIntents
import EventLogCore

@main
struct EventLogApp: App {
    private let container: ModelContainer

    init() {
        let container = try! SharedStore.container()
        // Temporary for the capability spike (Task 5); removed in Task 6.
        MainActor.assumeIsolated {
            let service = ProjectService(context: container.mainContext)
            let existing = Set(((try? service.activeProjects()) ?? []).map(\.name))
            for name in ["Test", "头疼"] where !existing.contains(name) {
                _ = try? service.createProject(name: name)
            }
        }
        // Siri only resolves `\(\.$project)` phrases for entities registered here. Later tasks must
        // call this again whenever the project list changes (create, rename, archive, delete).
        EventLogShortcuts.updateAppShortcutParameters()
        self.container = container
    }

    var body: some Scene {
        WindowGroup {
            SpikeView()
        }
        .modelContainer(container)
    }
}

/// Temporary spike screen: each project with its entry count.
struct SpikeView: View {
    @Query(sort: \Project.sortIndex) private var projects: [Project]

    var body: some View {
        VStack(spacing: 12) {
            Text("EventLog")
                .font(.title)
            ForEach(projects.filter { !$0.isArchived }) { project in
                Text("\(project.name): \(project.entries?.count ?? 0)")
                    .font(.title2.monospacedDigit())
                    .accessibilityIdentifier("entryCount-\(project.name)")
            }
        }
    }
}
