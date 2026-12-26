import SwiftUI
import SwiftData
import AppIntents
import EventLogCore
import os
import UserNotifications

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
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-inMemoryStore") {
                // UI tests: a fresh store per launch, never the real one.
                SharedStore.install(try Store.container(inMemory: true))
            }
            #endif
            let container = try SharedStore.container()
            // Fields a project editor detached but could not purge (the app was killed between
            // its save and the purge). App only: the widget never edits projects.
            ProjectService(context: container.mainContext).purgeDetachedFields()
            #if DEBUG
            if arguments.contains("-seedDemo") { try DemoSeed.run(in: container.mainContext) }
            if arguments.contains("-seedDemoHistory") { try DemoSeed.runHistory(in: container.mainContext) }
            if arguments.contains("-seedDemoStats") { try DemoSeed.runStatistics(in: container.mainContext) }
            if arguments.contains("-seedAdvanced") {
                try DemoSeed.runAdvanced(in: container.mainContext, defaults: AdvancedSettingsModel.appDefaults)
            }
            #endif
            // Siri only resolves `\(\.$project)` phrases for projects registered here; `HomeModel`
            // registers again whenever the project list changes.
            EventLogShortcuts.updateAppShortcutParameters()
            if !AppEnvironment.isTesting { UNUserNotificationCenter.current().delegate = ForegroundNotifications.shared }
            #if DEBUG
            // UI tests: `-trayTimeScale 5` stretches the tray's timeouts so they cannot race a test.
            let scale = UserDefaults.standard.double(forKey: "trayTimeScale")
            let model = HomeModel(context: container.mainContext, trayTimeScale: scale > 0 ? scale : 1)
            #else
            let model = HomeModel(context: container.mainContext)
            #endif
            launch = .ready(container: container, model: model)
        } catch {
            Logger(subsystem: "dev.tallyapp.app", category: "store").error("Launch failed: \(error)")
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
                Text("Quit the app and open it again. If this keeps happening, restart your device.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .accessibilityIdentifier("store-error")
    }
}
