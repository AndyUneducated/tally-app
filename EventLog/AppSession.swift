import EventLogCore
import Observation
import os
import SwiftData
import SwiftUI
import WidgetKit

/// Owns the open store: opens it, replaces it when a backup is restored, and holds what to show
/// when it cannot be opened. Every screen hangs off `phase`, so nothing keeps showing objects of a
/// store that has been replaced.
@MainActor @Observable
final class AppSession {
    enum Phase {
        case ready(ModelContainer, HomeModel)
        /// Restoring: no screen may hold a project or an entry meanwhile.
        case working
        case failed(Failure)
    }

    enum Failure: Equatable {
        /// The App Group is missing: there is no store to look at.
        case noAccess
        case unreadable
    }

    enum Notice: Equatable {
        case restored(Backup), restoreFailed
    }

    private(set) var phase: Phase = .working
    var notice: Notice?

    /// nil for a store that is not a file (UI tests).
    @ObservationIgnored private(set) var backups: BackupStore?
    @ObservationIgnored private let locate: () throws -> (store: URL, backups: BackupStore)
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let build: String
    @ObservationIgnored private let makeModel: (ModelContext) -> HomeModel
    @ObservationIgnored private let logger = Logger(subsystem: "dev.tallyapp.app", category: "store")

    private static let lastBuildKey = "store.lastOpenedBuild"
    /// The build whose copy before the update was made: a store that then fails to open is not copied
    /// again at every try, which would push out the older backups.
    private static let copiedBuildKey = "store.lastCopiedBuild"
    /// When the old days were repaired.
    private static let repairedKey = "store.dayKeysRepairedAt"

    /// - Parameter locate: the store file and its backups; the real ones by default.
    init(
        defaults: UserDefaults = .standard, build: String = DataTransfer.appVersion,
        locate: @escaping () throws -> (store: URL, backups: BackupStore) = {
            let url = try Store.storeURL()
            return (url, BackupStore(storeURL: url))
        },
        makeModel: @escaping (ModelContext) -> HomeModel
    ) {
        self.defaults = defaults
        self.build = build
        self.locate = locate
        self.makeModel = makeModel
    }

    /// A store in memory, already open.
    func use(_ container: ModelContainer) {
        SharedStore.install(container)
        phase = .ready(container, makeModel(container.mainContext))
    }

    /// Opens the store. Before a new version of the app opens (and perhaps migrates) it, a copy is
    /// made. Again on "Try again".
    func open() {
        do {
            let (url, backups) = try locate()
            self.backups = backups
            let lastBuild = defaults.string(forKey: Self.lastBuildKey)
            // The app was stopped while it made its very first store: there is nothing to lose.
            if Store.isEmptyFile(at: url), lastBuild == nil, backups.list().isEmpty {
                try FileManager.default.removeItem(at: url)
            }
            if lastBuild != build, defaults.string(forKey: Self.copiedBuildKey) != build,
               FileManager.default.fileExists(atPath: url.path) {
                do {
                    try backups.make(.update)
                    defaults.set(build, forKey: Self.copiedBuildKey)
                } catch { logger.error("No copy before the update: \(error)") }
            }
            let container = try Store.container(at: url)
            SharedStore.install(container)
            let projects = ProjectService(context: container.mainContext)
            // Fields a project editor detached but could not purge (the app was killed between
            // its save and the purge). App only: the widget never edits projects.
            projects.purgeDetachedFields()
            repairDayKeys(in: container.mainContext)
            defaults.set(build, forKey: Self.lastBuildKey)
            let model = makeModel(container.mainContext)
            model.backups = backups
            model.restoreBackup = { [weak self] in self?.restore($0) }
            phase = .ready(container, model)
        } catch {
            logger.error("The store did not open: \(error)")
            SharedStore.install(nil)
            phase = .failed(error as? StoreError == .appGroupUnavailable ? .noAccess : .unreadable)
        }
    }

    /// Once: days that versions before 0.7 stored in the phone's own calendar.
    private func repairDayKeys(in context: ModelContext) {
        guard defaults.object(forKey: Self.repairedKey) == nil else { return }
        do {
            let count = try EntryService(context: context).repairDayKeys()
            if count > 0 { logger.notice("Repaired the day of \(count) entries") }
            defaults.set(Date.now, forKey: Self.repairedKey)
        } catch { logger.error("Days not repaired: \(error)") }
    }

    /// When the app goes to the background.
    func backUpIfDue() {
        guard case .ready = phase, let backups else { return }
        do { try backups.makeDailyIfDue() } catch { logger.error("Daily backup failed: \(error)") }
    }

    // MARK: - Restoring

    /// Replaces everything with what `backup` holds. The screens close first; then the store is
    /// opened again, whether or not the restore went through.
    func restore(_ backup: Backup) {
        guard case .ready(let container, _) = phase, backups != nil else { return }
        phase = .working
        Task {
            // Let the closing screens go before their projects do.
            try? await Task.sleep(for: .milliseconds(300))
            await restore(backup, into: container)
        }
    }

    func restore(_ backup: Backup, into container: ModelContainer) async {
        guard let backups else { return }
        let restored: Bool
        do {
            try await Task.detached(priority: .userInitiated) { try backups.restore(backup, into: container) }.value
            restored = true
        } catch {
            logger.error("Restore failed: \(error)")
            restored = false
        }
        if restored { repairAgain(after: backup) }
        reopen(notice: restored ? .restored(backup) : .restoreFailed)
    }

    /// The store cannot be opened: puts `backup` (nil: a new, empty store) in its place. The
    /// unreadable files stay in the backup folder.
    func replaceUnreadableStore(with backup: Backup?) {
        guard case .failed(.unreadable) = phase, let backups else { return }
        do {
            try backups.replaceUnreadableStore(with: backup)
            if let backup { repairAgain(after: backup) }
            reopen(notice: backup.map(Notice.restored))
        } catch {
            logger.error("Store not replaced: \(error)")
            notice = .restoreFailed
        }
    }

    /// A backup from before the repair holds the old days.
    private func repairAgain(after backup: Backup) {
        if let repaired = defaults.object(forKey: Self.repairedKey) as? Date, backup.date < repaired {
            defaults.removeObject(forKey: Self.repairedKey)
        }
    }

    private func reopen(notice: Notice?) {
        open()
        if case .ready(_, let model) = phase { model.projectListChanged() }
        self.notice = notice
    }
}

/// The app's one window: the grid, or what stands in for it.
struct RootView: View {
    let session: AppSession
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .task { if case .failed = session.phase { session.open() } }   // as below, already active
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { session.backUpIfDue() }
                // Opened by the system before the phone was first unlocked: it opens now.
                if phase == .active, case .failed = session.phase { session.open() }
            }
            .alert(title, isPresented: Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } }),
                   presenting: session.notice) { _ in
                Button("OK", role: .cancel) {}
            } message: { notice in
                switch notice {
                case .restored(let backup):
                    Text("Tally is back to \(backup.date.formatted(date: .abbreviated, time: .shortened)). To undo this, restore the backup marked “Before a restore”.")
                case .restoreFailed:
                    Text("The backup couldn't be restored, and your data is unchanged.")
                }
            }
    }

    private var title: LocalizedStringKey {
        session.notice == .restoreFailed ? "Couldn't restore" : "Backup restored"
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .ready(_, let model): HomeView(model: model).id(ObjectIdentifier(model))
        case .working:
            ProgressView("Restoring…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .accessibilityIdentifier("restoring")
        case .failed(let failure): StoreErrorView(session: session, failure: failure)
        }
    }
}
