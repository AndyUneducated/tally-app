import Foundation
import SwiftData

extension ImportService {
    /// What `importCSV` would do: rows imported and rows skipped. Writes nothing.
    public func previewCSV(_ table: CSVTable, plan: CSVImportPlan) throws -> CSVImportResult {
        try runCSV(table, plan: plan, journal: nil)
    }

    /// Imports every row that reads; the others are skipped and listed. One save; new fields and
    /// options are created only when at least one row is imported.
    @discardableResult
    public func importCSV(_ table: CSVTable, plan: CSVImportPlan) throws -> CSVImportResult {
        let journal = WriteJournal()
        let result = try runCSV(table, plan: plan, journal: journal)
        if result.importedRows > 0 { try commit(journal) }
        return result
    }

    /// One mapped column while rows are read: the field's type and its options, with the ones rows
    /// add appended.
    private struct ColumnTarget {
        var name: String
        var type: FieldType
        var ratingMax: Int
        var field: FieldDefinition?
        var options: [FieldOption]
        var optionsChanged = false

        /// A live option first, then a removed one, by label in any case; else a new one when allowed.
        mutating func optionID(for label: String, canAdd: Bool) -> UUID? {
            let matches = options.filter { $0.label.caseInsensitiveCompare(label) == .orderedSame }
            if let match = matches.first(where: { !$0.isRemoved }) ?? matches.first { return match.id }
            guard canAdd else { return nil }
            let option = FieldOption(label: label)
            options.append(option)
            optionsChanged = true
            return option.id
        }
    }

    private struct ParsedRow {
        var day: LocalDay
        var time: Date?
        var values: [(column: Int, input: FieldInput)]
    }

    private func runCSV(_ table: CSVTable, plan: CSVImportPlan, journal: WriteJournal?) throws -> CSVImportResult {
        var project: Project?
        var newName: String?
        switch plan.target {
        case .existing(let id):
            guard let found = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })).first else {
                throw ImportError.projectNotFound
            }
            project = found
        case .newProject(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw ImportError.emptyProjectName }
            newName = trimmed
        }

        // Two columns on one field would each stage their own copy of its options and give an
        // entry two values for it.
        var mapped = Set<UUID>()
        for (index, column) in plan.columns.enumerated() where index != plan.dateColumn {
            if case .field(let id) = column, !mapped.insert(id).inserted { throw ImportError.fieldMappedTwice }
        }

        var targets: [Int: ColumnTarget] = [:]
        var timeColumn: Int?
        for (index, column) in plan.columns.enumerated() where index != plan.dateColumn && index < table.header.count {
            switch column {
            case .ignore:
                break
            case .time:
                if timeColumn == nil { timeColumn = index }
            case .field(let id):
                guard let field = (project?.fields ?? []).first(where: { $0.id == id }) else { continue }
                targets[index] = ColumnTarget(name: table.header[index], type: field.type, ratingMax: field.ratingMax,
                                              field: field, options: field.options)
            case .newField(let name, let type):
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                targets[index] = ColumnTarget(name: trimmed.isEmpty ? table.header[index] : trimmed, type: type,
                                              ratingMax: type == .rating ? Self.ratingMax(of: table, column: index) : 5,
                                              field: nil, options: [])
            }
        }
        let columns = targets.keys.sorted()

        var parsed: [ParsedRow] = []
        var skipped: [CSVSkippedRow] = []
        rows: for row in table.rows {
            guard !row.malformed else {
                skipped.append(CSVSkippedRow(line: row.line, problem: .unmatchedQuote))
                continue
            }
            let dateText = table.cell(row, plan.dateColumn)
            guard let date = CSVDate.parse(dateText) else {
                skipped.append(CSVSkippedRow(line: row.line, problem: .dateNotRecognised(value: dateText)))
                continue
            }
            var time = date.time
            if let timeColumn {
                let text = table.cell(row, timeColumn)
                if !text.isEmpty {
                    guard let parsed = CSVDate.parse(text), let instant = parsed.time else {
                        skipped.append(CSVSkippedRow(line: row.line, problem: .timeNotRecognised(value: text)))
                        continue
                    }
                    // The entry's day is the date column's. A time with an offset is an exact instant,
                    // which another time zone may write as the day before or after (the app's own
                    // CSV after a flight): it is kept. Any other time cell on another date keeps its
                    // clock time but moves to the row's day, so the two never disagree.
                    let shift = parsed.day.days(until: date.day)
                    time = shift == 0 || (parsed.isExact && abs(shift) == 1) ? instant : Calendar.current.date(byAdding: .day, value: shift, to: instant)
                }
            }
            var staged = targets
            var values: [(column: Int, input: FieldInput)] = []
            for column in columns {
                let text = table.cell(row, column)
                guard !text.isEmpty else { continue }
                let raw = column < row.fields.count ? row.fields[column] : text
                switch Self.convert(text, raw: raw, into: &staged[column]!) {
                case .success(let input): if let input { values.append((column, input)) }
                case .failure(let problem):
                    skipped.append(CSVSkippedRow(line: row.line, problem: problem.problem))
                    continue rows
                }
            }
            targets = staged
            parsed.append(ParsedRow(day: date.day, time: time, values: values))
        }

        // Each stored entry stands for one equal row, so genuine repeats in the file still count.
        var duplicates = 0
        if let project {
            var stored = Self.storedRows(of: project, fields: columns.compactMap { targets[$0]?.field?.id })
            let fresh = parsed.filter { row in
                guard let key = Self.key(of: row, targets: targets), let count = stored[key], count > 0 else { return true }
                stored[key] = count - 1
                duplicates += 1
                return false
            }
            if plan.skipsDuplicates { parsed = fresh }
        }

        guard let journal, !parsed.isEmpty else {
            return CSVImportResult(importedRows: parsed.count, skipped: skipped, duplicates: duplicates, projectID: project?.id)
        }

        // Nothing below may leave half an import pending: any throw undoes what was inserted.
        let target: Project
        do {
            target = try write(parsed, into: project, newName: newName, columns: columns, targets: targets, journal: journal)
        } catch {
            journal.undo(in: context)
            throw error
        }
        return CSVImportResult(importedRows: parsed.count, skipped: skipped, duplicates: duplicates, projectID: target.id)
    }

    /// What makes a row and a stored entry the same: the day, the time to the millisecond (what a
    /// CSV carries) and the value of every mapped field, unset ones included.
    private struct RowKey: Hashable {
        var day: Int
        var milliseconds: Int64?
        var values: [UUID: FieldInput]

        init(day: Int, time: Date?, values: [UUID: FieldInput]) {
            self.day = day
            milliseconds = time.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
            // Tags are a set: their order does not matter.
            self.values = values.mapValues { input in
                guard case .options(let ids) = input else { return input }
                return .options(ids.sorted { $0.uuidString < $1.uuidString })
            }
        }
    }

    /// nil when the row fills a field the project does not have yet: it is not there already.
    private static func key(of row: ParsedRow, targets: [Int: ColumnTarget]) -> RowKey? {
        var values: [UUID: FieldInput] = [:]
        for (column, input) in row.values {
            guard let field = targets[column]?.field else { return nil }
            values[field.id] = input
        }
        return RowKey(day: row.day.key, time: row.time, values: values)
    }

    private static func storedRows(of project: Project, fields: [UUID]) -> [RowKey: Int] {
        let mapped = Set(fields)
        var rows: [RowKey: Int] = [:]
        for entry in project.entries ?? [] {
            var values: [UUID: FieldInput] = [:]
            for value in entry.values ?? [] {
                guard let field = value.field, mapped.contains(field.id), let input = value.input(for: field.type) else { continue }
                values[field.id] = input
            }
            rows[RowKey(day: entry.dayKey, time: entry.occurredAt, values: values), default: 0] += 1
        }
        return rows
    }

    /// 10 when the column has a rating above 5 (and none above 10), else 5.
    private static func ratingMax(of table: CSVTable, column: Int) -> Int {
        let ratings = table.values(in: column).compactMap(CSVValues.number)
        return ratings.contains { $0 > 5 } && ratings.allSatisfy { $0 <= 10 } ? 10 : 5
    }

    private func write(
        _ parsed: [ParsedRow], into project: Project?, newName: String?, columns: [Int],
        targets: [Int: ColumnTarget], journal: WriteJournal
    ) throws -> Project {
        var targets = targets
        let projects = ProjectService(context: context, draftJournal: journal)
        let target = try project ?? projects.createProject(name: newName ?? "")
        for index in columns {
            guard var column = targets[index] else { continue }
            if let field = column.field {
                if column.optionsChanged {
                    journal.willEdit(field)
                    field.options = column.options
                }
            } else {
                let field = try projects.addField(to: target, name: column.name, type: column.type)
                field.options = column.options
                field.ratingMax = column.ratingMax
                column.field = field
            }
            targets[index] = column
        }
        for row in parsed {
            let entry = Entry()
            entry.dayKey = row.day.key
            entry.occurredAt = row.time
            context.insert(entry)
            journal.inserted(entry)
            entry.project = target
            for (column, input) in row.values {
                guard let field = targets[column]?.field else { continue }
                let value = FieldValue()
                context.insert(value)
                journal.inserted(value)
                value.entry = entry
                value.field = field
                switch input {
                case .number(let n): value.number = n
                case .bool(let b): value.bool = b
                case .text(let s): value.text = s
                case .options(let ids): value.optionIDs = ids
                }
            }
        }
        return target
    }

    private struct Problem: Error {
        var problem: CSVRowProblem
    }

    /// A number of the column's kind inside `FieldValueRange`, else "out of range".
    private static func ranged(_ n: Double, _ column: ColumnTarget, _ text: String) -> Result<FieldInput?, Problem> {
        guard FieldValueRange.accepts(n, type: column.type, ratingMax: column.ratingMax) else {
            return .failure(Problem(problem: .outOfRange(column: column.name, value: text)))
        }
        return .success(.number(n))
    }

    /// `text` is the trimmed cell (not empty); `raw` the cell as written (kept for text fields).
    private static func convert(_ text: String, raw: String, into column: inout ColumnTarget) -> Result<FieldInput?, Problem> {
        let name = column.name
        switch column.type {
        case .number:
            guard let n = CSVValues.number(text) else { return .failure(Problem(problem: .notANumber(column: name, value: text))) }
            return ranged(n, column, text)
        case .count:
            guard let n = CSVValues.number(text), n == n.rounded(), n >= 0 else {
                return .failure(Problem(problem: .notAWholeNumber(column: name, value: text)))
            }
            return ranged(n, column, text)
        case .rating:
            guard let n = CSVValues.number(text) else { return .failure(Problem(problem: .notANumber(column: name, value: text))) }
            return ranged(n, column, text)
        case .duration:
            guard let n = CSVValues.minutes(text), n >= 0 else { return .failure(Problem(problem: .notADuration(column: name, value: text))) }
            return ranged(n, column, text)
        case .boolean:
            guard let b = CSVValues.bool(text) else { return .failure(Problem(problem: .notYesOrNo(column: name, value: text))) }
            return .success(.bool(b))
        case .text:
            return .success(.text(raw))
        case .scale:
            guard let id = column.optionID(for: text, canAdd: false) else {
                return .failure(Problem(problem: .unknownLevel(column: name, value: text)))
            }
            return .success(.options([id]))
        case .singleChoice:
            return .success(.options([column.optionID(for: text, canAdd: true)!]))
        case .multiTag:
            // A single tag that itself contains a semicolon.
            if column.options.contains(where: { $0.label.caseInsensitiveCompare(text) == .orderedSame }),
               let id = column.optionID(for: text, canAdd: false) { return .success(.options([id])) }
            var ids: [UUID] = []
            for label in text.split(whereSeparator: { $0 == ";" || $0 == "；" }) {
                let trimmed = label.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, let id = column.optionID(for: trimmed, canAdd: true), !ids.contains(id) else { continue }
                ids.append(id)
            }
            return .success(ids.isEmpty ? nil : .options(ids))
        }
    }
}
