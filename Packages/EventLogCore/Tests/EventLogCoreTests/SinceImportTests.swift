import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Importing a Since export: merge by UUID, never overwrite, all in one save.
@MainActor
struct SinceImportTests {
    struct Refused: Error {}
    final class Switch { var failing = false }

    private func document(_ context: ModelContext) throws -> ExportDocument {
        try ExportService(context: context).document(of: .all)
    }

    /// The document as it would arrive: written into a zip archive and read back.
    private func roundTripped(_ document: ExportDocument) throws -> ExportDocument {
        guard case .since(let read) = try ImportSource.read(try ExportPackage.archive(for: document)) else {
            Issue.record("not read as a Since export")
            return document
        }
        return read
    }

    private func emptyStore() throws -> (ModelContainer, ImportService) {
        let container = try Store.container(inMemory: true)
        return (container, ImportService(context: ModelContext(container)))
    }

    @Test func exportThenImportIntoAnEmptyStoreReproducesEveryAttribute() throws {
        let fixture = try ExportFixture()
        let doc = try roundTripped(try document(fixture.context))
        let (container, importer) = try emptyStore()

        let preview = try importer.summarize(doc)
        #expect(preview == SinceImportSummary(newProjects: 2, newFields: 10, newEntries: 3, newValues: 10))
        #expect(try importer.importArchive(doc) == preview)
        #expect(try StoreSnapshot(container, millisecondDates: true) == StoreSnapshot(fixture.container, millisecondDates: true))
    }

    @Test func importingIntoTheSameStoreAddsNothing() throws {
        let fixture = try ExportFixture()
        let before = try StoreSnapshot(fixture.container)
        let doc = try roundTripped(try document(fixture.context))
        let importer = ImportService(context: fixture.context)

        let summary = try importer.importArchive(doc)
        #expect(summary == SinceImportSummary(existingProjects: 2, existingEntries: 3))
        #expect(!summary.hasChanges)
        #expect(try StoreSnapshot(fixture.container) == before)
    }

    @Test func partialOverlapAddsOnlyWhatIsNew() throws {
        let a = try ExportFixture()
        let (b, importer) = try emptyStore()
        try importer.importArchive(try roundTripped(try document(a.context)))

        // A moves on: a new entry, a new option, a new field, a new project.
        let place = try #require(a.fields[.singleChoice])
        let neck = try a.projects.addOption(to: place, label: "Neck")
        let mood = try a.projects.addField(to: a.headache, name: "Mood", type: .text)
        try a.entries.log(a.headache, on: LocalDay(year: 2026, month: 11, day: 29),
                          values: [place.id: .options([neck.id]), mood.id: .text("tired")])
        let cola = try a.projects.createProject(name: "Cola")
        try a.entries.logPast(cola, on: LocalDay(year: 2026, month: 11, day: 30))

        let doc = try roundTripped(try document(a.context))
        let summary = try importer.importArchive(doc)
        #expect(summary == SinceImportSummary(newProjects: 1, newFields: 1, newOptions: 1, newEntries: 2, newValues: 2,
                                              existingProjects: 2, existingEntries: 3))
        #expect(try StoreSnapshot(b, millisecondDates: true) == StoreSnapshot(a.container, millisecondDates: true))
    }

    @Test func existingDataIsNeverOverwritten() throws {
        let a = try ExportFixture()
        let doc = try document(a.context)
        try a.projects.rename(a.headache, to: "Renamed")
        let note = try #require(a.fields[.text])
        let entry = try #require(a.headache.entries?.first { $0.dayKey == 20261130 })
        try a.entries.setValue(.text("changed"), for: note, in: entry)
        try a.projects.renameOption(a.fields[.scale]!.options[0].id, in: a.fields[.scale]!, to: "Light")
        let before = try StoreSnapshot(a.container)

        let summary = try ImportService(context: a.context).importArchive(doc)
        #expect(!summary.hasChanges)
        #expect(try StoreSnapshot(a.container) == before)
    }

    @Test func aRefusedSaveLeavesTheStoreExactlyAsBefore() throws {
        let a = try ExportFixture()
        let doc = try document(a.context)
        let container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        // Something already there, which the import partly overlaps.
        try ImportService(context: context).importArchive(ExportDocument(
            exportedAt: doc.exportedAt, projects: [doc.projects[1]]))
        let before = try StoreSnapshot(container)

        let failSwitch = Switch()
        failSwitch.failing = true
        let importer = ImportService(context: context, save: { if failSwitch.failing { throw Refused() }; try $0.save() })
        #expect(throws: Refused.self) { try importer.importArchive(doc) }
        #expect(try StoreSnapshot(container) == before)
        #expect(context.insertedModelsArray.isEmpty)
        try context.save()
        #expect(try StoreSnapshot(container) == before, "nothing left pending")

        failSwitch.failing = false
        #expect(try importer.importArchive(doc).newProjects == 1)
        #expect(try StoreSnapshot(container, millisecondDates: true) == StoreSnapshot(a.container, millisecondDates: true))
    }

    @Test func unknownMajorVersionIsRejectedAndNewerMinorAccepted() throws {
        func json(_ version: String) -> Data {
            Data(#"{"format":"since-export","formatVersion":"\#(version)","exportedAt":"2026-11-30T20:00:00.000+08:00","projects":[],"future":1}"#.utf8)
        }
        #expect(throws: ImportError.unsupportedVersion("2.0")) { try ImportSource.read(json("2.0")) }
        #expect(throws: ImportError.unsupportedVersion("x")) { try ImportSource.read(json("x")) }
        guard case .since(let doc) = try ImportSource.read(json("1.7")) else {
            Issue.record("1.7 not accepted")
            return
        }
        #expect(doc.projects.isEmpty)
    }

    @Test func otherFilesAreRecognisedOrRefused() throws {
        #expect(throws: ImportError.notASinceExport) { try ImportSource.read(Data(#"{"foo": 1}"#.utf8)) }
        #expect(throws: ImportError.noDataFile) {
            try ImportSource.read(ZipWriter.archive([ZipFile(path: "a.txt", data: Data("x".utf8))]))
        }
        #expect(throws: ImportError.unreadable) { try ImportSource.read(Data("PK\u{3}\u{4}garbage".utf8)) }
        guard case .csv(let table) = try ImportSource.read(Data("date,x\n2026-11-30,1\n".utf8)) else {
            Issue.record("CSV not recognised")
            return
        }
        #expect(table.header == ["date", "x"])
    }

    @Test func invalidContentIsRefusedBeforeWriting() throws {
        let fixture = try ExportFixture()
        var doc = try document(fixture.context)
        doc.projects[0].entries[0].date = "30/11/2026"
        let (container, importer) = try emptyStore()
        #expect(throws: ImportError.self) { try importer.importArchive(doc) }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Project>()) == 0)
    }
}
