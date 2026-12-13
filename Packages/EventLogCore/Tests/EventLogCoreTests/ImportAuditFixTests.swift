import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Fixes from the 0.6.12 audit of import: a file (hand-edited, or from another tool) can no longer
/// create data the app itself could not.
@MainActor
struct ImportAuditFixTests {
    private let created = "2026-11-01T10:00:00.000+00:00"

    private func field(_ id: UUID, _ type: FieldType, ratingMax: Int = 5, decimals: Int = 2,
                       options: [FieldOption] = []) -> ExportField {
        ExportField(id: id, name: type.rawValue, type: type.rawValue, isRequired: false, isDisabled: false,
                    sortIndex: 0, unit: nil, decimals: decimals, ratingMax: ratingMax, options: options)
    }

    private func document(fields: [ExportField], values: [(UUID, ExportScalar)] = []) -> ExportDocument {
        let entries = values.map { fieldID, scalar in
            ExportEntry(id: UUID(), date: "2026-11-01", time: nil, createdAt: created,
                        values: [ExportValue(id: UUID(), fieldId: fieldID, value: scalar, labels: nil)])
        }
        let project = ExportProject(id: UUID(), name: "P", colorIndex: 0, sortIndex: 0, tracksTime: false,
                                    isArchived: false, createdAt: created, fields: fields, entries: entries)
        return ExportDocument(exportedAt: created, appVersion: nil, timeZone: nil, projects: [project])
    }

    private func imported(_ doc: ExportDocument) throws -> (ModelContext, SinceImportSummary) {
        let context = ModelContext(try Store.container(inMemory: true))
        let summary = try ImportService(context: context).importArchive(doc)
        return (context, summary)
    }

    @Test func ratingMaxAndDecimalsFollowTheEditorsRules() throws {
        let ids = (0..<5).map { _ in UUID() }
        let doc = document(fields: [field(ids[0], .rating, ratingMax: 0), field(ids[1], .rating, ratingMax: 7),
                                    field(ids[2], .rating, ratingMax: 100), field(ids[3], .number, decimals: 9),
                                    field(ids[4], .number, decimals: -2)],
                           values: [(ids[0], .number(3)), (ids[2], .number(10)), (ids[2], .number(11))])
        let (context, summary) = try imported(doc)
        let fields = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<FieldDefinition>()).map { ($0.id, $0) })
        #expect(fields[ids[0]]?.ratingMax == 5)
        #expect(fields[ids[1]]?.ratingMax == 5)
        #expect(fields[ids[2]]?.ratingMax == 10)
        #expect(fields[ids[3]]?.decimals == 3)
        #expect(fields[ids[4]]?.decimals == 0)
        // Values are checked against the normalized maximum: 3 of 5 and 10 of 10 fit, 11 does not.
        #expect(summary.newValues == 2)
        #expect(summary.skippedValues == 1)
        // And the app can write to them (FieldValueRange would refuse every rating of a maximum 0).
        let entry = try EntryService(context: context).logPast(try #require(fields[ids[0]]?.project), on: LocalDay(year: 2026, month: 12, day: 1))
        try EntryService(context: context).setValue(.number(5), for: try #require(fields[ids[0]]), in: entry)
    }

    @Test func singleChoiceAndScaleTakeExactlyOneOption() throws {
        let a = FieldOption(label: "A"), b = FieldOption(label: "B")
        let choice = UUID(), scale = UUID(), tags = UUID()
        let doc = document(
            fields: [field(choice, .singleChoice, options: [a, b]),
                     field(scale, .scale, options: [FieldOption(id: UUID(), label: "Low"), FieldOption(id: UUID(), label: "High")]),
                     field(tags, .multiTag, options: [FieldOption(id: UUID(), label: "x")])],
            values: [(choice, .options([a.id, b.id])), (choice, .options([b.id]))])
        let (context, summary) = try imported(doc)
        #expect(summary.newValues == 1)
        #expect(summary.skippedValues == 1)
        #expect(try context.fetch(FetchDescriptor<FieldValue>()).map(\.optionIDs) == [[b.id]])
    }

    @Test func multipleChoiceKeepsEachOptionOnce() throws {
        let x = FieldOption(label: "x"), y = FieldOption(label: "y")
        let tags = UUID()
        let doc = document(fields: [field(tags, .multiTag, options: [x, y])],
                           values: [(tags, .options([x.id, y.id, x.id]))])
        let (context, _) = try imported(doc)
        #expect(try context.fetch(FetchDescriptor<FieldValue>()).map(\.optionIDs) == [[x.id, y.id]])
    }

    /// A time cell written on another date than the date cell moves to the row's date with its
    /// clock time. (A time with an offset on the row's own date is an exact instant and is kept,
    /// even where it falls on another local day: `CSVImportTests.goodRowsImportAndBadRowsAreListed`.)
    @Test func csvTimeOnAnotherDayKeepsItsClockTimeOnTheRowsDay() throws {
        let context = ModelContext(try Store.container(inMemory: true))
        let table = try CSVTable(records: CSV.parse(Data("Date,Time\n2026-12-01,2026-12-02 10:30\n2026-12-03,2026-12-03 07:05\n".utf8)))
        let plan = CSVImportPlan(target: .newProject(name: "T"), dateColumn: 0, columns: [.ignore, .time])
        let result = try ImportService(context: context).importCSV(table, plan: plan)
        #expect(result.importedRows == 2)
        let entries = try context.fetch(FetchDescriptor<Entry>()).sorted { $0.dayKey < $1.dayKey }
        for entry in entries {
            let time = try #require(entry.occurredAt)
            #expect(LocalDay(date: time) == entry.day, "the time is on the entry's own day")
        }
        let clock = entries.map { Calendar.current.dateComponents([.hour, .minute], from: $0.occurredAt!) }
        #expect(clock.map(\.hour) == [10, 7])
        #expect(clock.map(\.minute) == [30, 5])
    }
}
