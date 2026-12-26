import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Importing a plain CSV into a project: date column, column mapping, bad rows skipped and listed.
@MainActor
struct CSVImportTests {
    struct Refused: Error {}

    private func table(_ text: String) throws -> CSVTable {
        try CSVTable(records: CSV.parse(Data(text.utf8)))
    }

    @Test func columnsAreAnalysed() throws {
        let t = try table("""
        日期,Pain,Mood,Note,Empty
        2026-11-01,3,good,a,
        2026/11/02,5.5,bad,b,
        2026-11-03T08:00:00+08:00,-1,good,c,
        2026-11-04,2,ok,d,
        2026-11-05,2,ok,e,
        2026-11-06,2,ok,f,
        2026-11-07,2,ok,g,
        2026-11-08,2,ok,h,
        2026-11-09,2,ok,i,
        """)
        #expect(t.header == ["日期", "Pain", "Mood", "Note", "Empty"])
        #expect(t.rows.count == 9)
        #expect(t.suggestedDateColumn == 0)
        #expect(t.inferredType(of: 1) == .number)
        #expect(t.inferredType(of: 2) == .singleChoice)
        #expect(t.inferredType(of: 3) == .text, "nine distinct values")
        #expect(t.inferredType(of: 4) == nil, "nothing in it")
    }

    @Test func dateColumnIsFoundByContentWhenNotByName() throws {
        #expect(try table("what,when\nx,2026-11-30\ny,2026/12/01\n").suggestedDateColumn == 1)
        #expect(try table("Date,x\n30.11.2026,1\n").suggestedDateColumn == 0, "named date wins")
        #expect(try table("a,b\nx,y\n").suggestedDateColumn == nil)
    }

    @Test func dateFormats() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func parse(_ s: String) -> CSVDate? { CSVDate.parse(s, calendar: calendar) }
        #expect(parse("2026-11-30") == CSVDate(day: LocalDay(year: 2026, month: 11, day: 30), time: nil))
        #expect(parse(" 2026/1/5 ")?.day == LocalDay(year: 2026, month: 1, day: 5))
        #expect(parse("2026-11-30T08:15:00+08:00")
                == CSVDate(day: LocalDay(year: 2026, month: 11, day: 30), time: Date(timeIntervalSince1970: 1_795_997_700), isExact: true))
        #expect(parse("2026-11-30T00:15:00Z")?.time == Date(timeIntervalSince1970: 1_795_997_700))
        #expect(parse("2026-11-30T00:15:00Z")?.day == LocalDay(year: 2026, month: 11, day: 30), "the date as written")
        #expect(parse("2026-11-30 08:15")?.time == Date(timeIntervalSince1970: 1_795_997_700), "no offset: local time")
        #expect(parse("2026-11-30 08:15")?.isExact == false)
        #expect(parse("2026-11-30T08:15:00.250+08:00")?.time == Date(timeIntervalSince1970: 1_795_997_700.25))
        #expect(parse("30/11/2026") == nil)
        #expect(parse("2026-02-30") == nil)
        #expect(parse("") == nil)
    }

    private static let mixed = """
    date,Pain,Temperature,Took medicine,Severity,Tags,Where,Extra,Junk
    2026-11-01,3,38.5,yes,中,"a; new",x,hello,zzz
    yesterday,3,38.5,yes,中,a,x,hello,zzz
    2026-11-03,7,38.5,yes,中,a,x,hello,zzz
    2026-11-04,3,hot,yes,中,a,x,hello,zzz
    2026-11-05,3,38.5,maybe,中,a,x,hello,zzz
    2026-11-06,3,38.5,yes,超重,a,x,hello,zzz

    2026-11-02T08:00:00+08:00,,,,,,y,,
    """

    /// A project with a field of each kind the mixed CSV maps onto.
    private func target() throws -> (ModelContainer, ModelContext, Project, [String: FieldDefinition]) {
        let container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        let service = ProjectService(context: context)
        let project = try service.createProject(name: "Headache")
        var fields: [String: FieldDefinition] = [:]
        for (name, type) in [("Pain", FieldType.rating), ("Temperature", .number), ("Took medicine", .boolean),
                             ("Severity", .scale), ("Tags", .multiTag), ("Where", .singleChoice)] {
            fields[name] = try service.addField(to: project, name: name, type: type)
        }
        for label in ["轻", "中", "重"] { try service.addOption(to: fields["Severity"]!, label: label) }
        try service.addOption(to: fields["Tags"]!, label: "A")
        try service.addOption(to: fields["Where"]!, label: "x")
        return (container, context, project, fields)
    }

    @Test func goodRowsImportAndBadRowsAreListed() throws {
        let (container, context, project, fields) = try target()
        let t = try table(Self.mixed)
        var plan = CSVImportPlan.suggested(for: t, target: .existing(project.id), fields: project.fields ?? [])
        #expect(plan.dateColumn == 0)
        #expect(plan.columns[1] == .field(fields["Pain"]!.id), "matched by name")
        #expect(plan.columns[7] == .newField(name: "Extra", type: .singleChoice))
        plan.columns[7] = .newField(name: "Extra", type: .text)
        plan.columns[8] = .ignore

        let importer = ImportService(context: context)
        let preview = try importer.previewCSV(t, plan: plan)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Entry>()) == 0, "a preview writes nothing")
        let result = try importer.importCSV(t, plan: plan)
        #expect(result == preview)
        #expect(result.importedRows == 2)
        #expect(result.skipped == [
            CSVSkippedRow(line: 3, problem: .dateNotRecognised(value: "yesterday")),
            CSVSkippedRow(line: 4, problem: .outOfRange(column: "Pain", value: "7")),
            CSVSkippedRow(line: 5, problem: .notANumber(column: "Temperature", value: "hot")),
            CSVSkippedRow(line: 6, problem: .notYesOrNo(column: "Took medicine", value: "maybe")),
            CSVSkippedRow(line: 7, problem: .unknownLevel(column: "Severity", value: "超重")),
        ])

        let fresh = ModelContext(container)
        let entries = try fresh.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.dayKey)]))
        #expect(entries.map(\.dayKey) == [20261101, 20261102])
        #expect(entries[0].occurredAt == nil)
        #expect(entries[1].occurredAt == Date(timeIntervalSince1970: 1_793_577_600))
        let first = Dictionary(uniqueKeysWithValues: (entries[0].values ?? []).map { ($0.field!.name, $0) })
        #expect(first["Pain"]?.number == 3)
        #expect(first["Temperature"]?.number == 38.5)
        #expect(first["Took medicine"]?.bool == true)
        let tags = try #require(fresh.fetch(FetchDescriptor<FieldDefinition>()).first { $0.name == "Tags" })
        #expect(tags.options.map(\.label) == ["A", "new"], "matched case-insensitively; one added")
        #expect(first["Tags"]?.optionIDs == tags.options.map(\.id))
        #expect(first["Severity"]?.optionIDs == [fields["Severity"]!.options[1].id])
        #expect(first["Extra"]?.text == "hello")
        #expect(first["Extra"]?.field?.type == .text)
        #expect((entries[1].values ?? []).count == 1, "empty cells stay unset")
        let place = try #require(fresh.fetch(FetchDescriptor<FieldDefinition>()).first { $0.name == "Where" })
        #expect(place.options.map(\.label) == ["x", "y"])
        #expect(try fresh.fetch(FetchDescriptor<FieldDefinition>()).contains { $0.name == "Junk" } == false)
    }

    @Test func intoANewProjectWithInferredFields() throws {
        let container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        let t = try table("Mood,when,Score\ngood,2026-11-01,1\nbad,2026-11-02,2.5\ngood,2026-11-03,\n")
        let plan = CSVImportPlan.suggested(for: t, target: .newProject(name: " Moods "), fields: [])
        #expect(plan.dateColumn == 1)
        #expect(plan.columns == [.newField(name: "Mood", type: .singleChoice), .ignore, .newField(name: "Score", type: .number)])
        let result = try ImportService(context: context).importCSV(t, plan: plan)
        #expect(result.importedRows == 3 && result.skipped.isEmpty)

        let project = try #require(ModelContext(container).fetch(FetchDescriptor<Project>()).first)
        #expect(project.id == result.projectID)
        #expect(project.name == "Moods")
        let fields = (project.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        #expect(fields.map(\.name) == ["Mood", "Score"])
        #expect(fields[0].options.map(\.label) == ["good", "bad"])
        #expect(project.entries?.count == 3)
    }

    @Test func aRefusedSaveLeavesTheStoreExactlyAsBefore() throws {
        let (container, context, project, _) = try target()
        let before = try StoreSnapshot(container)
        let t = try table(Self.mixed)
        let plan = CSVImportPlan.suggested(for: t, target: .existing(project.id), fields: project.fields ?? [])
        let importer = ImportService(context: context, save: { _ in throw Refused() })
        #expect(throws: Refused.self) { try importer.importCSV(t, plan: plan) }
        #expect(try StoreSnapshot(container) == before)
        #expect(context.insertedModelsArray.isEmpty)
        try context.save()
        #expect(try StoreSnapshot(container) == before, "nothing left pending")

        let newPlan = CSVImportPlan.suggested(for: t, target: .newProject(name: "X"), fields: [])
        #expect(throws: Refused.self) { try importer.importCSV(t, plan: newPlan) }
        try context.save()
        #expect(try StoreSnapshot(container) == before)
    }

    /// The same ranges as a Since import: a duration 0 ... 1e7 minutes, a count a whole number
    /// 0 ... 1e12, a number |x| <= 1e12, a rating 1 ... max. Anything else skips the row.
    @Test func valuesOutsideTheImportRangesSkipTheRow() throws {
        let container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        let t = try table("""
            date,Lasted,Times,Weight
            2026-11-01,10000000,1000000000000,-1000000000000
            2026-11-02,10000001,,
            2026-11-03,,1000000000001,
            2026-11-04,,,1000000000001
            2026-11-05,999999999999999999:00,,
            2026-11-06,166667:00,,
            2026-11-07,-1,,
            """)
        let plan = CSVImportPlan(target: .newProject(name: "Ranges"), dateColumn: 0, columns: [
            .ignore, .newField(name: "Lasted", type: .duration), .newField(name: "Times", type: .count),
            .newField(name: "Weight", type: .number)])
        let result = try ImportService(context: context).importCSV(t, plan: plan)
        #expect(result.importedRows == 1)
        #expect(result.skipped == [
            CSVSkippedRow(line: 3, problem: .outOfRange(column: "Lasted", value: "10000001")),
            CSVSkippedRow(line: 4, problem: .outOfRange(column: "Times", value: "1000000000001")),
            CSVSkippedRow(line: 5, problem: .outOfRange(column: "Weight", value: "1000000000001")),
            CSVSkippedRow(line: 6, problem: .outOfRange(column: "Lasted", value: "999999999999999999:00")),
            CSVSkippedRow(line: 7, problem: .outOfRange(column: "Lasted", value: "166667:00")),
            CSVSkippedRow(line: 8, problem: .notADuration(column: "Lasted", value: "-1")),
        ])
        let values = try ModelContext(container).fetch(FetchDescriptor<FieldValue>())
        #expect(Set(values.compactMap(\.number)) == [1e7, 1e12, -1e12])
    }

    /// Seen in the 0.6 import screenshots: a short file's free-text notes (every value
    /// different) and a minutes column with one "1:30" were both offered as single choice.
    @Test func shortColumnsAreInferredByWhatTheyHold() throws {
        let t = try table("""
            date,Notes,Lasted,Where,Mood
            2026-11-01,Woke up with it,45,Home,good
            2026-11-02,After a long meeting,1:30,Office,bad
            2026-11-03,Short one,20,Home,good
            """)
        #expect(t.inferredType(of: 1) == .text, "all different: free text")
        #expect(t.inferredType(of: 2) == .duration, "minutes, one written as h:mm")
        #expect(t.inferredType(of: 3) == .singleChoice, "a value repeats: choices")
        #expect(t.inferredType(of: 4) == .singleChoice)
    }

    @Test func emptyOrHeaderOnlyFilesAreRefused() {
        #expect(throws: ImportError.emptyCSV) { try CSVTable(records: []) }
        #expect(throws: ImportError.emptyCSV) { try CSVTable(records: CSV.parse(Data("a,b\n".utf8))) }
    }
}
