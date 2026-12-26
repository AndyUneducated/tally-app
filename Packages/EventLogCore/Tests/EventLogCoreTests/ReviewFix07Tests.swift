import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Findings of the 0.7 review.
@MainActor
struct ReviewFix07Tests {
    private func table(_ text: String) throws -> CSVTable { try CSVTable(records: CSV.parse(Data(text.utf8))) }

    /// A field of the user's called "Time": the app's own CSV still maps back onto itself.
    @Test func ownCSVMapsBackWhenAFieldIsCalledTime() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let projects = ProjectService(context: context)
        let project = try projects.createProject(name: "Run")
        let time = try projects.addField(to: project, name: "Time", type: .duration)
        let entry = try EntryService(context: context).logNow(project)
        try EntryService(context: context).setValue(.number(45), for: time, in: entry)
        let document = try ExportService(context: context).document(of: .all)
        let table = try CSVTable(records: CSV.parse(CSV.document(ExportPackage.csvRows(for: document.projects[0]))))
        #expect(table.header == ["date", "time", "Time (2)"])
        let plan = CSVImportPlan.suggested(for: table, target: .existing(project.id), fields: project.fields ?? [])
        #expect(plan.columns == [.ignore, .time, .field(time.id)])
        let result = try ImportService(context: context).previewCSV(table, plan: plan)
        #expect(result.skipped.isEmpty && result.duplicates == 1)
    }

    /// Two fields of one name: each column finds its own.
    @Test func equalFieldNamesAreNotMappedTwice() throws {
        let container = try Store.container(inMemory: true)
        let projects = ProjectService(context: container.mainContext)
        let project = try projects.createProject(name: "A")
        let first = try projects.addField(to: project, name: "Dose", type: .number)
        let second = try projects.addField(to: project, name: "Dose", type: .number)
        let table = try table("date,Dose,Dose (2)\n2026-12-01,1,2\n")
        let plan = CSVImportPlan.suggested(for: table, target: .existing(project.id), fields: [first, second])
        #expect(Set(plan.columns) == [.ignore, .field(first.id), .field(second.id)])
    }

    @Test(arguments: [("4\n5", 5, 2), ("7\n5", 10, 2), ("12\n4", 5, 1)])
    func newRatingFieldsTakeTheirScaleFromTheColumn(_ cells: String, _ expected: Int, _ rows: Int) throws {
        let container = try Store.container(inMemory: true)
        let text = "date,Mood\n" + cells.split(separator: "\n").map { "2026-12-01,\($0)\n" }.joined()
        let plan = CSVImportPlan(target: .newProject(name: "A"), dateColumn: 0, columns: [.ignore, .newField(name: "Mood", type: .rating)])
        let result = try ImportService(context: container.mainContext).importCSV(try table(text), plan: plan)
        #expect(result.importedRows == rows)
        #expect(try container.mainContext.fetch(FetchDescriptor<FieldDefinition>()).map(\.ratingMax) == [expected])
    }

    @Test(arguments: [Double.infinity, .nan, 1e300, -5])
    func aHugeStoredDurationDoesNotCrash(_ stored: Double) {
        let entry = DurationEntry(stored: stored)
        #expect(entry.isRevealed && entry.hours >= 0)
    }

    /// Restoring a removed option brings back that one, not a live one renamed to its label.
    @Test func aRemovedOptionIsRestoredByItsOwnID() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let projects = ProjectService(context: context), entries = EntryService(context: context)
        let project = try projects.createProject(name: "A")
        let field = try projects.addField(to: project, name: "Where", type: .singleChoice)
        let removed = try projects.addOption(to: field, label: "Home"), live = try projects.addOption(to: field, label: "Work")
        try entries.setValue(.options([removed.id]), for: field, in: try entries.logNow(project))
        try projects.removeOption(removed.id, from: field)
        try projects.renameOption(live.id, in: field, to: "Home")
        try projects.restoreOption(removed.id, in: field)
        #expect(field.options.map(\.id) == [removed.id, live.id])
        #expect(field.options.allSatisfy { !$0.isRemoved })
    }

    /// A background context exports one project by its id.
    @Test func exportsRunOffTheMainActor() async throws {
        let container = try Store.container(inMemory: true)
        let projects = ProjectService(context: container.mainContext)
        let project = try projects.createProject(name: "Cola"), id = project.id
        try projects.createProject(name: "Other")
        try EntryService(context: container.mainContext).logNow(project)
        let archive = try await Task.detached {
            try ExportService(context: ModelContext(container)).archive(of: .projectID(id))
        }.value
        #expect(archive.fileName.hasPrefix("Tally-Cola-"))
        guard case .since(let document) = try ImportSource.read(archive.data) else { Issue.record("not an export"); return }
        #expect(document.projects.map(\.name) == ["Cola"] && document.projects[0].entries.count == 1)
    }
}
