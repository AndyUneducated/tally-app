import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Fixes from the 0.2 review: each test failed before its fix.
@MainActor
struct ReviewFixTests {
    // MARK: 1. Two CSV columns on one field

    @Test func twoColumnsMappedToOneFieldAreRefused() throws {
        let container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        let service = ProjectService(context: context)
        let project = try service.createProject(name: "P")
        let field = try service.addField(to: project, name: "Where", type: .singleChoice)
        try service.addOption(to: field, label: "X")
        let before = try StoreSnapshot(container)
        let table = try CSVTable(records: CSV.parse(Data("date,a,b\n2026-11-01,Y,Z\n".utf8)))
        let plan = CSVImportPlan(target: .existing(project.id), dateColumn: 0,
                                 columns: [.ignore, .field(field.id), .field(field.id)])
        let importer = ImportService(context: context)
        #expect(throws: ImportError.fieldMappedTwice) { try importer.previewCSV(table, plan: plan) }
        #expect(throws: ImportError.fieldMappedTwice) { try importer.importCSV(table, plan: plan) }
        try context.save()
        #expect(try StoreSnapshot(container) == before)
    }

    // MARK: 2. Quotes

    @Test func aQuoteInsideAnUnquotedFieldIsLiteral() throws {
        let records = try CSV.parse(Data("a,b\n1,5\" screen\n2,ok\n3,ok\n".utf8))
        #expect(records.map(\.fields) == [["a", "b"], ["1", "5\" screen"], ["2", "ok"], ["3", "ok"]])
        #expect(records.allSatisfy { !$0.malformed })
    }

    @Test func anUnclosedQuoteMarksItsRowAndKeepsTheRest() throws {
        let records = try CSV.parse(Data("a,b\n1,\"open\n2,ok\n3,ok\n".utf8))
        #expect(records.map(\.line) == [1, 2, 3, 4])
        #expect(records.map(\.malformed) == [false, true, false, false])
        #expect(records[2].fields == ["2", "ok"])

        let table = try CSVTable(records: records)
        let container = try Store.container(inMemory: true)
        let plan = CSVImportPlan(target: .newProject(name: "Q"), dateColumn: 0, columns: [.ignore, .ignore])
        let t2 = try CSVTable(records: CSV.parse(Data("date,b\n2026-11-01,\"open\n2026-11-02,ok\n".utf8)))
        let result = try ImportService(context: ModelContext(container)).importCSV(t2, plan: plan)
        #expect(result.importedRows == 1)
        #expect(result.skipped == [CSVSkippedRow(line: 2, problem: .unmatchedQuote)])
        _ = table
    }

    // MARK: 3. Zip bombs

    @Test func anEntryClaimingTooMuchIsRefusedBeforeInflating() throws {
        let big = ZipFile(path: "data.json", data: Data(repeating: 0x20, count: 200_000))
        let archive = ZipWriter.archive([big])
        #expect(throws: ZipError.tooLarge) { try ZipReader.files(in: archive, limit: 100_000) }
        #expect(throws: ZipError.tooLarge) {
            try ZipReader.files(in: ZipWriter.archive([big, big]), limit: 300_000)
        }
        #expect(try ZipReader.files(in: archive, limit: 200_000).count == 1)
    }

    @Test func onlyTheChosenEntriesAreInflated() throws {
        var archive = ZipWriter.archive([
            ZipFile(path: "csv/a.csv", data: Data("hello hello hello hello".utf8)),
            ZipFile(path: "data.json", data: Data("{}".utf8)),
        ])
        archive[30 + 9 + 2] ^= 0xFF   // damage the CSV, which an import never needs
        let files = try ZipReader.files(in: archive, including: { $0.hasSuffix("data.json") })
        #expect(files.map(\.path) == ["data.json"])
    }

    // MARK: 4. Malformed exports

    private func document(_ fixture: ExportFixture) throws -> ExportDocument {
        try ExportService(context: fixture.context).document(of: .all)
    }

    @Test func idsRepeatedInOneFileAreImportedOnce() throws {
        let fixture = try ExportFixture()
        var doc = try document(fixture)
        // The second project borrows a field, an entry and an option id of the first.
        let borrowedField = doc.projects[0].fields[0]
        var borrowedEntry = doc.projects[0].entries[0]
        borrowedEntry.values = []
        doc.projects[1].fields.append(borrowedField)
        doc.projects[1].entries.append(borrowedEntry)
        doc.projects[1].fields[0].options = [doc.projects[0].fields[1].options[0]]

        let container = try Store.container(inMemory: true)
        let importer = ImportService(context: ModelContext(container))
        let preview = try importer.summarize(doc)
        let summary = try importer.importArchive(doc)
        #expect(summary == preview)
        #expect(summary.skippedFields == 1 && summary.skippedEntries == 1 && summary.skippedOptions == 1)
        let fresh = ModelContext(container)
        let fieldIDs = try fresh.fetch(FetchDescriptor<FieldDefinition>()).map(\.id)
        #expect(Set(fieldIDs).count == fieldIDs.count)
        let entryIDs = try fresh.fetch(FetchDescriptor<Entry>()).map(\.id)
        #expect(Set(entryIDs).count == entryIDs.count)
        let optionIDs = try fresh.fetch(FetchDescriptor<FieldDefinition>()).flatMap { $0.options.map(\.id) }
        #expect(Set(optionIDs).count == optionIDs.count)
    }

    @Test func optionValuesMustBelongToTheirField() throws {
        let fixture = try ExportFixture()
        var doc = try document(fixture)
        let index = try #require(doc.projects[0].entries[1].values.firstIndex { $0.value == .options([fixture.fields[.singleChoice]!.options[1].id]) })
        doc.projects[0].entries[1].values[index].value = .options([UUID()])
        let container = try Store.container(inMemory: true)
        let importer = ImportService(context: ModelContext(container))
        #expect(try importer.summarize(doc).skippedValues == 1)
        let summary = try importer.importArchive(doc)
        #expect(summary.skippedValues == 1 && summary.newValues == 9)
        let stored = try ModelContext(container).fetch(FetchDescriptor<FieldValue>())
        let options = Set(try ModelContext(container).fetch(FetchDescriptor<FieldDefinition>()).flatMap { $0.options.map(\.id) })
        #expect(stored.allSatisfy { Set($0.optionIDs).isSubset(of: options) })
    }

    @Test func aFieldOfAnUnknownTypeIsSkippedNotFatal() throws {
        let fixture = try ExportFixture()
        var doc = try document(fixture)
        doc.projects[0].fields[8].type = "location"   // Notes
        let container = try Store.container(inMemory: true)
        let summary = try ImportService(context: ModelContext(container)).importArchive(doc)
        #expect(summary.skippedFields == 1 && summary.skippedValues == 1)
        #expect(summary.newFields == 9 && summary.newEntries == 3)
    }

    @Test func anEntryOfAnotherProjectCountsTheSameInPreviewAndImport() throws {
        let fixture = try ExportFixture()
        var doc = try document(fixture)
        let stolen = doc.projects[0].entries[1]
        doc.projects[1].entries.append(stolen)
        let importer = ImportService(context: fixture.context)
        let preview = try importer.summarize(doc)
        #expect(preview.skippedEntries == 1)
        #expect(try importer.importArchive(doc) == preview)
    }

    // MARK: Minor

    @Test func typeInferenceGoesByMajorityAndKnowsYesNoAndDurations() throws {
        var rows = (1...20).map { "2026-11-\(String(format: "%02d", min($0, 28))),\($0),\($0 % 2 == 0 ? "yes" : "no"),1:\(String(format: "%02d", $0))" }
        rows[3] = "2026-11-04,n/a,是,0:30"
        let table = try CSVTable(records: CSV.parse(Data((["date,n,b,d"] + rows).joined(separator: "\n").utf8)))
        #expect(table.inferredType(of: 1) == .number, "19 of 20 are numbers")
        #expect(table.inferredType(of: 2) == .boolean)
        #expect(table.inferredType(of: 3) == .duration)

        let container = try Store.container(inMemory: true)
        let plan = CSVImportPlan.suggested(for: table, target: .newProject(name: "N"), fields: [])
        let result = try ImportService(context: ModelContext(container)).importCSV(table, plan: plan)
        #expect(result.importedRows == 19)
        #expect(result.skipped == [CSVSkippedRow(line: 5, problem: .notANumber(column: "n", value: "n/a"))])
    }

    @Test func readmeSeparatesOptionsAndNamesTheCSVColumns() throws {
        let fixture = try ExportFixture()
        let readme = String(decoding: ExportPackage.files(for: try document(fixture))[0].data, as: UTF8.self)
        #expect(readme.contains("`熬夜` · `Stress` · `Wine, red` (removed)"))
        #expect(readme.contains("1 = `轻` · 2 = `中` · 3 = `重`"))
        #expect(readme.contains("| date | `date (2)` | `text` |"), "the CSV column of a field named like a fixed column")
        #expect(readme.contains("## Old/one: \\\"x\\\"?") || readme.contains("## Old/one: \"x\"?"))
        #expect(!readme.contains("\n## Old/one: \"x\"? #"))
    }

    @Test func dataJSONKeysAreSorted() throws {
        let fixture = try ExportFixture()
        let json = String(decoding: ExportPackage.files(for: try document(fixture))[1].data, as: UTF8.self)
        let exportedAt = try #require(json.range(of: "\"exportedAt\""))
        let format = try #require(json.range(of: "\"format\""))
        let projects = try #require(json.range(of: "\"projects\""))
        #expect(exportedAt.lowerBound < format.lowerBound && format.lowerBound < projects.lowerBound)
    }
}
