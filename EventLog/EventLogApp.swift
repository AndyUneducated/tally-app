import SwiftUI
import SwiftData
import AppIntents
import EventLogCore

@main
struct EventLogApp: App {
    /// The store opens once, here; a failure shows an error screen instead of crashing.
    private enum Launch {
        case ready(container: ModelContainer, model: HomeModel)
        case failed
    }

    private let launch: Launch

    init() {
        do {
            if ProcessInfo.processInfo.arguments.contains("-inMemoryStore") {
                // UI tests: a fresh store per launch, never the real one.
                SharedStore.install(try Store.container(inMemory: true))
            }
            let container = try SharedStore.container()
            // Siri only resolves `\(\.$project)` phrases for projects registered here; `HomeModel`
            // registers again whenever the project list changes.
            EventLogShortcuts.updateAppShortcutParameters()
            launch = .ready(container: container, model: HomeModel(context: container.mainContext))
        } catch {
            launch = .failed
        }
    }

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .ready(_, let model): HomeView(model: model)
            case .failed: StoreErrorView()
            }
        }
    }
}

struct StoreErrorView: View {
    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 8) {
                Text("Can't open your data")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Quit EventLog and open it again. If this keeps happening, restart your device.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .accessibilityIdentifier("store-error")
    }
}
