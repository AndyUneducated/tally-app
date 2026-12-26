import Foundation
import SwiftData
import Testing
@testable import EventLogCore

@MainActor
struct BackupTests {
    private let folder: TestFolder
    private let store: URL
    private let backups: BackupStore

    init() throws {
        folder = try TestFolder()
        store = folder.url.appending(path: "EventLog.store")
        backups = BackupStore(storeURL: store, folder: folder.url.appending(path: "Backups"))
    }

    /// Every kind of value, an archived project, a removed option and a day key no export could carry.
    private func fill(_ container: ModelContainer) throws {
        let context = container.mainContext
        let projects = ProjectService(context: context), entries = EntryService(context: context)
        let headache = try projects.createProject(name: "头疼")
        let old = try projects.createProject(name: "Old")
        try projects.setArchived(old, true)
        let note = try projects.addField(to: headache, name: "Note", type: .text)
        let tags = try projects.addField(to: headache, name: "Tags", type: .multiTag)
        let a = try projects.addOption(to: tags, label: "a"), b = try projects.addOption(to: tags, label: "b")
        for index in 0..<5 {
            let entry = try entries.logNow(headache)
            try entries.setValue(.text("n\(index)"), for: note, in: entry)
            try entries.setValue(.options([a.id, b.id]), for: tags, in: entry)
        }
        try projects.removeOption(b.id, from: tags)
        try entries.logPast(old, on: LocalDay(year: 2020, month: 2, day: 29)).dayKey = 14480230
        try context.save()
    }

    @Test func aBackupIsACompleteCopyMadeWhileTheStoreIsOpen() throws {
        let container = try Store.container(at: store)
        try fill(container)
        let backup = try backups.make(.manual)
        #expect(backup.projects == 2 && backup.entries == 6 && backup.reason == .manual)
        #expect(backups.list() == [backup])
        #expect(try StoreSnapshot(try Store.container(at: backup.url)) == StoreSnapshot(container))
    }

    @Test func restoringBringsBackExactlyTheOldDataAndCanBeUndone() throws {
        let container = try Store.container(at: store)
        try fill(container)
        let before = try StoreSnapshot(container)
        let backup = try backups.make(.manual)

        let context = container.mainContext
        let project = try #require(try context.fetch(FetchDescriptor<Project>()).first { !$0.isArchived })
        try ProjectService(context: context).rename(project, to: "Changed")
        try EntryService(context: context).delete(try #require(project.entries?.first))
        try ProjectService(context: context).createProject(name: "New")
        let changed = try StoreSnapshot(container)
        #expect(changed != before)

        try backups.restore(backup, into: container)
        #expect(try StoreSnapshot(container) == before)
        let undo = try #require(backups.list().first { $0.reason == .restore })
        try backups.restore(undo, into: container)
        #expect(try StoreSnapshot(container) == changed)

        // What the app does next: a new container on the same file, and it goes on working.
        let reopened = try Store.container(at: store)
        let projects = try ProjectService(context: reopened.mainContext).activeProjects()
        #expect(Set(projects.map(\.name)) == ["Changed", "New"])
        try EntryService(context: reopened.mainContext).logNow(projects[0])
    }

    @Test func aRefusedRestoreChangesNothing() throws {
        let container = try Store.container(at: store)
        try fill(container)
        let backup = try backups.make(.manual)
        try ProjectService(context: container.mainContext).createProject(name: "New")
        let now = try StoreSnapshot(container)
        #expect(throws: CocoaError.self) {
            try backups.restore(backup, into: container) { _ in throw CocoaError(.fileWriteOutOfSpace) }
        }
        #expect(try StoreSnapshot(container) == now)
    }

    @Test func dailyBackupsComeOnceADayAndOnlyAfterAChange() throws {
        let container = try Store.container(at: store)
        let start = Date.now.addingTimeInterval(60)   // after the store file's last change
        #expect(try !backups.makeDailyIfDue(now: start), "nothing to back up yet")
        try fill(container)
        #expect(try backups.makeDailyIfDue(now: start))
        #expect(try !backups.makeDailyIfDue(now: start.addingTimeInterval(3600)), "within a day")
        #expect(try !backups.makeDailyIfDue(now: start.addingTimeInterval(90_000)), "unchanged since")
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(80_000)], ofItemAtPath: store.path)
        #expect(try backups.makeDailyIfDue(now: start.addingTimeInterval(90_000)))
    }

    @Test func oldBackupsGoDailyAndOthersApart() throws {
        let container = try Store.container(at: store)
        try fill(container)
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        try backups.make(.delete, now: start)
        for day in 1...(BackupStore.dailyLimit + 3) { try backups.make(.daily, now: start.addingTimeInterval(Double(day) * 86_400)) }
        let all = backups.list()
        #expect(all.filter { $0.reason == .daily }.count == BackupStore.dailyLimit)
        #expect(all.filter { $0.reason == .delete }.map(\.date) == [start], "daily backups never push it out")
        #expect(all.map(\.date) == all.map(\.date).sorted(by: >))
        // Two in the same second both stay.
        let first = try backups.make(.delete, now: start.addingTimeInterval(5)), second = try backups.make(.delete, now: start.addingTimeInterval(5))
        #expect(first.url != second.url)
    }

    @Test func backupsMadeByHandAreNotPushedOutByOthers() throws {
        try fill(try Store.container(at: store))
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let manual = try backups.make(.manual, now: start)
        for minute in 1...(BackupStore.otherLimit + 2) { try backups.make(.delete, now: start.addingTimeInterval(Double(minute) * 60)) }
        #expect(backups.list().contains(manual))
        #expect(backups.list().filter { $0.reason == .delete }.count == BackupStore.otherLimit)
    }

    @Test func aBackupFromTheFutureDoesNotStopDailyOnes() throws {
        try fill(try Store.container(at: store))
        try backups.make(.daily, now: .now.addingTimeInterval(365 * 86_400))
        #expect(try backups.makeDailyIfDue(now: .now.addingTimeInterval(60)))
    }

    /// A backup that reads back with less than it should hold never replaces anything.
    @Test func aBackupThatIsNotWholeIsRefused() throws {
        let container = try Store.container(at: store)
        try fill(container)
        let good = try backups.make(.manual), before = try StoreSnapshot(container)
        let short = Backup(url: good.url, date: good.date, reason: good.reason, projects: good.projects, entries: good.entries + 1)
        #expect(throws: CocoaError.self) { try backups.restore(short, into: container) }
        #expect(try StoreSnapshot(container) == before)
    }

    @Test func anUnreadableStoreIsMovedAsideNeverDeleted() throws {
        do { try fill(try Store.container(at: store)) }
        let before = try StoreSnapshot(try Store.container(at: store))
        let backup = try backups.make(.daily)
        for part in StoreFile.parts(of: store) { try? FileManager.default.removeItem(at: part) }
        let garbage = Data(repeating: 0x41, count: 8192)
        try garbage.write(to: store)
        #expect(throws: (any Error).self) { try Store.container(at: store) }
        #expect(throws: (any Error).self) { try backups.make(.update) }
        #expect(backups.list() == [backup], "no broken backup is left behind")
        #expect(try ZipReader.files(in: backups.rawStoreArchive()).first?.data == garbage)

        try backups.replaceUnreadableStore(with: backup)
        #expect(try StoreSnapshot(try Store.container(at: store)) == before)
        let aside = try #require(try FileManager.default.contentsOfDirectory(at: backups.folder, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.hasPrefix("Unreadable-") })
        #expect(try Data(contentsOf: aside.appending(path: "EventLog.store")) == garbage)
        #expect(backups.list() == [backup])
    }

    @Test func aFailedReplacementPutsTheFilesBack() throws {
        let garbage = Data("garbage".utf8)
        try garbage.write(to: store)
        let missing = Backup(url: folder.url.appending(path: "none.store"), date: .now, reason: .daily, projects: 1, entries: 1)
        #expect(throws: (any Error).self) { try backups.replaceUnreadableStore(with: missing) }
        #expect(try Data(contentsOf: store) == garbage)
    }

    @Test func anEmptyFileIsNoticed() throws {
        #expect(!Store.isEmptyFile(at: store), "no file at all: a first launch")
        try Data().write(to: store)
        #expect(throws: StoreError.emptyFile) { try Store.container(at: store) }
    }

    /// An import on a background context: what screens hold shows it after the app's usual reload.
    @Test func importsOnAnotherContextReachHeldObjects() async throws {
        let container = try Store.container(at: store)
        try fill(container)
        let document = try ExportService(context: container.mainContext).document(of: .all)

        let other = try Store.container(at: folder.url.appending(path: "Other.store"))
        let context = other.mainContext
        let service = ProjectService(context: context)
        // The same project, without its entries and with one option less.
        var partial = document
        for index in partial.projects.indices { partial.projects[index].entries = [] }
        let tags = try #require(partial.projects[0].fields.firstIndex { $0.name == "Tags" })
        partial.projects[0].fields[tags].options.removeLast()
        try ImportService(context: context).importArchive(partial)
        let held = try #require(try service.activeProjects().first)
        let heldTags = try #require(held.fields?.first { $0.name == "Tags" })
        #expect(held.entries?.count == 0 && heldTags.options.count == 1)

        let added = try await Task.detached { try ImportService(context: ModelContext(other)).importArchive(document) }.value
        #expect(added.newEntries == 6)
        _ = try service.activeProjects()
        #expect(held.entries?.count == 5)
        _ = try context.fetch(FetchDescriptor<FieldDefinition>())
        #expect(heldTags.options.count == 2)
        // And it can be written to and deleted like any other.
        try EntryService(context: context).logNow(held)
        try service.delete(held)
        #expect(try ModelContext(other).fetchCount(FetchDescriptor<FieldValue>()) == 0)
    }
}
