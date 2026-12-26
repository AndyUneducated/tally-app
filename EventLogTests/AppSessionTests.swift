import EventLogCore
import Foundation
import SwiftData
import Testing
@testable import EventLog

/// Opening, restoring and rescuing the store as the app does it, on files of the test's own.
@MainActor @Suite(.serialized)
struct AppSessionTests {
    private final class Files {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Session-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suite = "Session-\(UUID().uuidString)"
        var store: URL { folder.appending(path: "EventLog.store") }
        var backups: BackupStore { BackupStore(storeURL: store, folder: folder.appending(path: "Backups")) }
        var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    private func session(_ files: Files, build: String = "1") -> AppSession {
        let store = files.store, backups = files.backups
        return AppSession(defaults: files.defaults, build: build, locate: { (store, backups) }, makeModel: {
            HomeModel(context: $0, projectListDidChange: {}, widgetsDidChange: {})
        })
    }

    private func model(_ session: AppSession) throws -> HomeModel {
        guard case .ready(_, let model) = session.phase else { throw CocoaError(.featureUnsupported) }
        return model
    }

    private func add(_ name: String, to model: HomeModel) {
        var draft = model.newDraft()
        draft.name = name
        #expect(model.save(draft))
    }

    @Test func aNewVersionCopiesTheStoreBeforeOpeningIt() throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        let first = session(files)
        first.open()
        #expect(files.backups.list().isEmpty, "nothing to copy at the first launch")
        add("Cola", to: try model(first))
        session(files).open()
        #expect(files.backups.list().isEmpty, "the same version")
        session(files, build: "2").open()
        #expect(files.backups.list().map(\.reason) == [.update])
        #expect(files.backups.list().first?.projects == 1)
    }

    @Test func deletingAProjectCanBeTakenBack() async throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        let session = session(files)
        session.open()
        let before = try model(session)
        add("Cola", to: before)
        before.tap(try #require(before.projects.first))
        before.dismissTray()
        #expect(before.delete(try #require(before.projects.first)))
        #expect(before.projects.isEmpty)

        let backup = try #require(files.backups.list().first)
        #expect(backup.reason == .delete && backup.entries == 1)
        guard case .ready(let container, _) = session.phase else { return }
        await session.restore(backup, into: container)
        let after = try model(session)
        #expect(after !== before)
        #expect(after.projects.map(\.name) == ["Cola"])
        #expect(after.projects.first?.entries?.count == 1)
        #expect(session.notice == .restored(backup))
        #expect(files.backups.list().contains { $0.reason == .restore })
    }

    @Test func aDamagedStoreIsRescuedFromTheLatestBackup() throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        do {
            let session = session(files)
            session.open()
            add("Cola", to: try model(session))
            session.backUpIfDue()
        }
        let backup = try #require(files.backups.list().first)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: files.store.path + suffix) }
        try Data(repeating: 0x41, count: 8192).write(to: files.store)

        let session = session(files)
        session.open()
        guard case .failed(.unreadable) = session.phase else { Issue.record("it opened"); return }
        session.replaceUnreadableStore(with: backup)
        #expect(try model(session).projects.map(\.name) == ["Cola"])
        #expect(session.notice == .restored(backup))
    }

    /// SQLite can read it, SwiftData cannot: one copy before the update, however often it is tried.
    @Test func tryingAgainDoesNotPushOutOlderBackups() throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        do {
            let session = session(files)
            session.open()
            add("Cola", to: try model(session))
        }
        let store = files.store, backups = files.backups
        var opened = 0
        let failing = AppSession(defaults: files.defaults, build: "2", locate: {
            opened += 1
            return (store, backups)
        }, makeModel: { HomeModel(context: $0, projectListDidChange: {}, widgetsDidChange: {}) })
        failing.open()
        files.defaults.set("1", forKey: "store.lastOpenedBuild")   // as if it had not opened
        failing.open()
        failing.open()
        #expect(opened == 3)
        #expect(backups.list().map(\.reason) == [.update])
    }

    @Test func anEmptyStoreFileIsOnlyReplacedSilentlyBeforeTheFirstLaunch() throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        try Data().write(to: files.store)
        let first = session(files)
        first.open()
        _ = try model(first)

        let later = try Files()
        later.defaults.set("1", forKey: "store.lastOpenedBuild")
        try Data().write(to: later.store)
        let second = session(later)
        second.open()
        guard case .failed(.unreadable) = second.phase else { Issue.record("a new store took its place"); return }
        second.replaceUnreadableStore(with: nil)
        #expect(try model(second).projects.isEmpty)
    }

    @Test func aMissingAppGroupIsNotTreatedAsDamage() throws {
        defer { SharedStore.install(nil) }
        let session = AppSession(defaults: UserDefaults(suiteName: "none")!, locate: { throw StoreError.appGroupUnavailable },
                                 makeModel: { HomeModel(context: $0) })
        session.open()
        guard case .failed(.noAccess) = session.phase else { Issue.record("wrong screen"); return }
    }

    /// After an import, what the screens already hold is current, so an edit does not write old
    /// options back.
    @Test func importsBackUpFirstAndRefreshHeldFields() async throws {
        defer { SharedStore.install(nil) }
        let files = try Files()
        let session = session(files)
        session.open()
        let model = try model(session)
        let project = try model.projectService.createProject(name: "Cola")
        let field = try model.projectService.addField(to: project, name: "Size", type: .singleChoice)
        try model.projectService.addOption(to: field, label: "S")
        let table = try CSVTable(records: CSV.parse(Data("date,Size\n2026-12-01,L\n".utf8)))
        let plan = CSVImportPlan.suggested(for: table, target: .existing(project.id), fields: [field])
        let transfer = DataTransfer(model: model)
        #expect(try await transfer.previewCSV(table, plan: plan).importedRows == 1)
        #expect(try await transfer.importCSV(table, plan: plan).importedRows == 1)
        #expect(files.backups.list().map(\.reason) == [.import])
        #expect(field.options.map(\.label) == ["S", "L"])
        #expect(project.entries?.count == 1)
        try model.projectService.addOption(to: field, label: "M")
        #expect(field.options.map(\.label) == ["S", "L", "M"])
    }
}
