import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Importing the same table again adds nothing, while genuine repeats still count; and a time with
/// an offset survives being written in another time zone.
@MainActor
struct CSVDuplicateTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private let project: Project

    init() throws {
        container = try Store.container(inMemory: true)
        let projects = ProjectService(context: container.mainContext)
        project = try projects.createProject(name: "Cola")
        try projects.addField(to: project, name: "Cans", type: .count)
        try projects.addField(to: project, name: "Tags", type: .multiTag)
    }

    private func table(_ text: String) throws -> CSVTable { try CSVTable(records: CSV.parse(Data(text.utf8))) }

    private func plan(_ table: CSVTable) -> CSVImportPlan {
        .suggested(for: table, target: .existing(project.id), fields: project.fields ?? [])
    }

    private var count: Int { (try? context.fetchCount(FetchDescriptor<Entry>())) ?? -1 }

    @Test func theSameFileTwiceAddsNothing() throws {
        // Two equal rows are two cans on one day, not a duplicate of each other.
        let table = try table("date,Cans,Tags\n2026-12-01,1,a; b\n2026-12-01,1,a; b\n2026-12-02,2,\n")
        let service = ImportService(context: context)
        #expect(try service.importCSV(table, plan: plan(table)).importedRows == 3)

        let again = try service.importCSV(table, plan: plan(table))
        #expect(again.importedRows == 0 && again.duplicates == 3)
        #expect(count == 3)
        #expect(try service.previewCSV(table, plan: plan(table)) == again, "the preview says the same")
    }

    @Test func onlyRowsBeyondTheStoredOnesAreNew() throws {
        let service = ImportService(context: context)
        let one = try table("date,Cans\n2026-12-01,1\n")
        try service.importCSV(one, plan: plan(one))
        let more = try table("date,Cans\n2026-12-01,1\n2026-12-01,1\n2026-12-01,2\n2026-12-01,\n")
        let result = try service.importCSV(more, plan: plan(more))
        #expect(result.duplicates == 1 && result.importedRows == 3)
        #expect(count == 4)
    }

    @Test func duplicatesCanBeImportedOnRequest() throws {
        let service = ImportService(context: context)
        let table = try table("date,Cans\n2026-12-01,1\n")
        var plan = plan(table)
        try service.importCSV(table, plan: plan)
        plan.skipsDuplicates = false
        let result = try service.importCSV(table, plan: plan)
        #expect(result.duplicates == 1 && result.importedRows == 1)
        #expect(count == 2)
    }

    @Test func tagOrderDoesNotMatterAndANewDetailIsNotADuplicate() throws {
        let service = ImportService(context: context)
        let first = try table("date,Tags\n2026-12-01,a; b\n")
        try service.importCSV(first, plan: plan(first))
        let swapped = try table("date,Tags\n2026-12-01,b; a\n")
        #expect(try service.previewCSV(swapped, plan: plan(swapped)).duplicates == 1)
        let extra = try table("date,Tags,Note\n2026-12-01,a; b,hello\n")
        #expect(try service.previewCSV(extra, plan: plan(extra)).duplicates == 0)
    }

    /// Logged at 08:00 in Shanghai, exported in Los Angeles (where it was still the day before).
    @Test func ownCSVFromAnotherTimeZoneIsRecognizedAndKeepsItsInstant() throws {
        let instant = try #require(ExportDates.parseTimestamp("2026-12-25T00:00:00.123Z"))
        let entry = Entry()
        entry.dayKey = 20261225
        entry.occurredAt = instant
        context.insert(entry)
        entry.project = project
        try context.save()
        let document = try ExportService(context: context)
            .document(of: .all, timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        let table = try CSVTable(records: CSV.parse(CSV.document(ExportPackage.csvRows(for: document.projects[0]))))
        #expect(try ImportService(context: context).previewCSV(table, plan: plan(table)).duplicates == 1)

        let fresh = CSVImportPlan(target: .newProject(name: "Copy"), dateColumn: 0, columns: [.ignore, .time, .ignore, .ignore])
        let result = try ImportService(context: context).importCSV(table, plan: fresh)
        let copy = try #require(try context.fetch(FetchDescriptor<Project>()).first { $0.id == result.projectID }?.entries?.first)
        #expect(copy.dayKey == 20261225)
        #expect(abs(try #require(copy.occurredAt).timeIntervalSince(instant)) < 0.001)
    }
}
