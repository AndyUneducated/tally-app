import Foundation

/// How a CSV table goes into a project: which project, which column is the date, and what each
/// other column becomes.
public struct CSVImportPlan: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case existing(UUID)
        case newProject(name: String)
    }

    public enum Column: Hashable, Sendable {
        case ignore
        /// The time of day: an ISO 8601 date and time, which sets the entry's time.
        case time
        case field(UUID)
        case newField(name: String, type: FieldType)
    }

    public var target: Target
    public var dateColumn: Int
    /// One per header column; the date column's own entry is not used.
    public var columns: [Column]
    /// Leaves out rows whose entry is already in the project (see `CSVImportResult.duplicates`).
    public var skipsDuplicates: Bool

    public init(target: Target, dateColumn: Int, columns: [Column], skipsDuplicates: Bool = true) {
        self.target = target
        self.dateColumn = dateColumn
        self.columns = columns
        self.skipsDuplicates = skipsDuplicates
    }

    /// The date column found by name or content (else the first); a column named time / 时间 whose
    /// cells are dates with times sets the time, even where a field has that name; a column named like one of `fields` (any case) maps
    /// to it; any other non-empty column becomes a new field of its inferred type; empty ones are ignored.
    public static func suggested(for table: CSVTable, target: Target, fields: [FieldDefinition]) -> CSVImportPlan {
        let dateColumn = table.suggestedDateColumn ?? 0
        let usable = fields.filter { !$0.isDisabled }
        // Before the names of fields: a project may have a "Time" field of its own.
        let timeColumn = table.header.indices.first { index in
            guard index != dateColumn, ["time", "时间"].contains(table.header[index].lowercased()) else { return false }
            let values = table.values(in: index)
            return !values.isEmpty && values.allSatisfy { CSVDate.parse($0)?.time != nil }
        }
        var taken = Set<UUID>()
        func field(named name: String) -> FieldDefinition? {
            (usable + fields).first { !taken.contains($0.id) && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        let columns: [Column] = table.header.indices.map { index in
            guard index != dateColumn else { return .ignore }
            if index == timeColumn { return .time }
            let name = table.header[index]
            // The app's own CSV writes a name an earlier column has as "Time (2)".
            if let field = field(named: name) ?? field(named: name.replacing(/\ \(\d+\)$/, with: "")) {
                taken.insert(field.id)
                return .field(field.id)
            }
            guard let type = table.inferredType(of: index) else { return .ignore }
            return .newField(name: name, type: type)
        }
        return CSVImportPlan(target: target, dateColumn: dateColumn, columns: columns)
    }
}

/// Why a CSV row was skipped. `column` is the header name; `value` the cell as written (trimmed).
public enum CSVRowProblem: Equatable, Sendable {
    case dateNotRecognised(value: String)
    case timeNotRecognised(value: String)
    case notANumber(column: String, value: String)
    case notAWholeNumber(column: String, value: String)
    case notADuration(column: String, value: String)
    case notYesOrNo(column: String, value: String)
    /// A number outside the import ranges: a rating outside 1…max, a duration over 10 million
    /// minutes, a count or number beyond 1e12 (see `FieldValueRange`).
    case outOfRange(column: String, value: String)
    /// A level that is not one of the field's levels (levels are never added by an import).
    case unknownLevel(column: String, value: String)
    /// A quote opened in this row is never closed; the row is left out, the rows after it are read.
    case unmatchedQuote
}

public struct CSVSkippedRow: Equatable, Sendable {
    /// The line of the file the row starts on (the header is line 1).
    public var line: Int
    public var problem: CSVRowProblem

    public init(line: Int, problem: CSVRowProblem) {
        self.line = line
        self.problem = problem
    }
}

public struct CSVImportResult: Equatable, Sendable {
    public var importedRows: Int
    public var skipped: [CSVSkippedRow]
    /// Rows that match an entry the project already has: same day, same time and the same value in
    /// every mapped field. Each stored entry accounts for one row, so a file with three equal rows
    /// where two are stored has two duplicates. Left out of `importedRows` when the plan skips them.
    public var duplicates = 0
    /// The project the rows went into (nil in a preview into a new project).
    public var projectID: UUID?
}

/// What importing a Since export adds, and what it finds already there.
public struct SinceImportSummary: Equatable, Sendable {
    public var newProjects: Int
    public var newFields: Int
    public var newOptions: Int
    public var newEntries: Int
    public var newValues: Int
    public var existingProjects: Int
    public var existingEntries: Int
    /// Values that could not be placed: their field is unknown or of another type, or the entry
    /// already has a value for that field.
    public var skippedValues: Int
    /// Fields of a type this app does not know, or whose id another field in the file already has.
    public var skippedFields = 0
    /// Entries whose id appears earlier in the file, or belongs to another project here.
    public var skippedEntries = 0
    /// Options whose id another field (here or earlier in the file) already has.
    public var skippedOptions = 0

    public init(newProjects: Int = 0, newFields: Int = 0, newOptions: Int = 0, newEntries: Int = 0, newValues: Int = 0,
                existingProjects: Int = 0, existingEntries: Int = 0, skippedValues: Int = 0) {
        self.newProjects = newProjects
        self.newFields = newFields
        self.newOptions = newOptions
        self.newEntries = newEntries
        self.newValues = newValues
        self.existingProjects = existingProjects
        self.existingEntries = existingEntries
        self.skippedValues = skippedValues
    }

    public var hasChanges: Bool { newProjects + newFields + newOptions + newEntries + newValues > 0 }
}
