import SwiftUI
import SwiftData
import EventLogCore

@main
struct EventLogApp: App {
    private let container: ModelContainer

    init() {
        let container = try! SharedStore.container()
        // Temporary for the capability spike (Task 5); removed in Task 6.
        MainActor.assumeIsolated {
            let service = ProjectService(context: container.mainContext)
            if (try? service.activeProjects().isEmpty) == true {
                _ = try? service.createProject(name: "Test")
            }
        }
        self.container = container
    }

    var body: some Scene {
        WindowGroup {
            SpikeView()
        }
        .modelContainer(container)
    }
}

/// Temporary spike screen: shows the entry count of the first project.
struct SpikeView: View {
    @Query(sort: \Project.sortIndex) private var projects: [Project]

    var body: some View {
        VStack(spacing: 12) {
            Text("EventLog")
                .font(.title)
            if let project = projects.first(where: { !$0.isArchived }) {
                Text(project.name)
                Text("Entries: \(project.entries?.count ?? 0)")
                    .font(.largeTitle.monospacedDigit())
                    .accessibilityIdentifier("entryCount")
            }
        }
    }
}
