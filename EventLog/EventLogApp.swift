import SwiftUI
import SwiftData
import AppIntents
import EventLogCore
import UserNotifications

@main
struct EventLogApp: App {
    private let session: AppSession

    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        // UI tests: `-trayTimeScale 5` stretches the tray's timeouts so they cannot race a test.
        let scale = UserDefaults.standard.double(forKey: "trayTimeScale")
        let makeModel = { HomeModel(context: $0, trayTimeScale: scale > 0 ? scale : 1) }
        if let session = Self.testSession(arguments, makeModel: makeModel) {
            self.session = session
        } else {
            session = AppSession(makeModel: makeModel)
            session.open()
        }
        #else
        session = AppSession(makeModel: { HomeModel(context: $0) })
        session.open()
        #endif
        // Siri only resolves `\(\.$project)` phrases for projects registered here; `HomeModel`
        // registers again whenever the project list changes.
        EventLogShortcuts.updateAppShortcutParameters()
        if !AppEnvironment.isTesting { UNUserNotificationCenter.current().delegate = ForegroundNotifications.shared }
    }

    var body: some Scene {
        WindowGroup { RootView(session: session) }
    }

    #if DEBUG
    /// UI tests never touch the real store. `-inMemoryStore`: a fresh one per launch.
    /// `-temporaryStore`: a fresh file, with backups. `-damagedStore`: a file that does not open,
    /// with a backup of the demo projects. `-seed…` fills any of them.
    private static func testSession(_ arguments: [String], makeModel: @escaping (ModelContext) -> HomeModel) -> AppSession? {
        let inMemory = arguments.contains("-inMemoryStore"), damaged = arguments.contains("-damagedStore")
        guard inMemory || damaged || arguments.contains("-temporaryStore") else {
            if arguments.contains(where: { $0.hasPrefix("-seed") }), let container = try? SharedStore.container() {
                try? seed(arguments, container.mainContext)
            }
            return nil
        }
        do {
            if inMemory {
                let container = try Store.container(inMemory: true)
                try seed(arguments, container.mainContext)
                let session = AppSession(makeModel: makeModel)
                session.use(container)
                return session
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "TestStore", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let good = folder.appending(path: "Good.store"), bad = folder.appending(path: "Bad.store")
            let backups = folder.appending(path: "Backups")
            let container = try Store.container(at: good)
            try seed(arguments, container.mainContext)
            if damaged {
                try BackupStore(storeURL: good, folder: backups).make(.daily)
                try Data(repeating: 0x41, count: 8192).write(to: bad)
            }
            let url = damaged ? bad : good
            let defaults = UserDefaults(suiteName: "TestStore")!
            defaults.removePersistentDomain(forName: "TestStore")
            let session = AppSession(defaults: defaults, locate: { (url, BackupStore(storeURL: url, folder: backups)) }, makeModel: makeModel)
            session.open()
            return session
        } catch { fatalError("Test store: \(error)") }
    }

    private static func seed(_ arguments: [String], _ context: ModelContext) throws {
        if arguments.contains("-seedDemo") { try DemoSeed.run(in: context) }
        if arguments.contains("-seedDemoHistory") { try DemoSeed.runHistory(in: context) }
        if arguments.contains("-seedDemoStats") { try DemoSeed.runStatistics(in: context) }
        if arguments.contains("-seedManyProjects") { try DemoSeed.runMany(in: context) }
        if arguments.contains("-seedAdvanced") {
            try DemoSeed.runAdvanced(in: context, defaults: AdvancedSettingsModel.appDefaults)
        }
    }
    #endif
}
