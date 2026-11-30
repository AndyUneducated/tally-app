import Foundation

/// The files of an export archive, all derived from one `ExportDocument`:
/// `README.md`, `data.json`, `schema.json` and `csv/<project>.csv`.
public enum ExportPackage {
    public static func files(for document: ExportDocument) -> [ZipFile] {
        let csvNames = csvFileNames(for: document)
        var files = [
            ZipFile(path: "README.md", data: Data(ExportReadme.text(for: document, csvNames: csvNames).utf8)),
            ZipFile(path: "data.json", data: dataJSON(document)),
            ZipFile(path: "schema.json", data: Data(ExportSchema.json.utf8)),
        ]
        for (project, name) in zip(document.projects, csvNames) {
            files.append(ZipFile(path: name, data: CSV.document(csvRows(for: project))))
        }
        return files
    }

    public static func archive(for document: ExportDocument, modified: Date = .now, calendar: Calendar = .current) throws -> Data {
        ZipWriter.archive(files(for: document), modified: modified, calendar: calendar)
    }

    /// `Since-export-2026-11-30.zip`, or `Since-<project>-2026-11-30.zip`.
    public static func fileName(projectName: String?, on day: LocalDay) -> String {
        "Since-" + (projectName.map(FileNames.sanitized) ?? "export") + "-" + ExportDates.day(day) + ".zip"
    }

    /// `csv/<sanitised project name>.csv`, unique within the archive.
    static func csvFileNames(for document: ExportDocument) -> [String] {
        FileNames.unique(document.projects.map { FileNames.sanitized($0.name) }).map { "csv/\($0).csv" }
    }

    static func dataJSON(_ document: ExportDocument) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]   // stable diffs
        // Every value is finite (non-finite numbers are not exported), so this cannot fail.
        return (try? encoder.encode(document)) ?? Data()
    }

    /// Header (`date`, `time`, then one column per field by `sortIndex`) and one row per entry.
    static func csvRows(for project: ExportProject) -> [[String]] {
        let fields = project.fields
        var rows = [csvHeader(for: project)]
        for entry in project.entries {
            let byField = Dictionary(entry.values.map { ($0.fieldId, $0.value) }, uniquingKeysWith: { a, _ in a })
            var row = [entry.date, entry.time ?? ""]
            for field in fields {
                row.append(byField[field.id].map { cell($0, field: field) } ?? "")
            }
            rows.append(row)
        }
        return rows
    }

    /// `date`, `time`, then the field names; a name taken by an earlier column gets ` (2)`.
    static func csvHeader(for project: ExportProject) -> [String] {
        FileNames.unique(["date", "time"] + project.fields.map(\.name))
    }

    /// Numbers plainly (`38.5`, `2`), booleans `true`/`false`, options by label (`; ` between tags).
    static func cell(_ value: ExportScalar, field: ExportField) -> String {
        switch value {
        case .number(let n): return number(n)
        case .bool(let b): return b ? "true" : "false"
        case .text(let s): return s
        case .options(let ids):
            let labels = Dictionary(field.options.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
            return ids.compactMap { labels[$0] }.joined(separator: "; ")
        }
    }

    /// `2` for whole numbers, otherwise the shortest form that reads back exactly (`38.5`).
    static func number(_ n: Double) -> String {
        if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        return "\(n)"
    }
}

/// File names that every system accepts: no `/ \ : * ? " < > |` or control characters, trimmed,
/// no leading dot (a hidden file), never empty.
public enum FileNames {
    public static func sanitized(_ name: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        var result = String(name.trimmingCharacters(in: .whitespacesAndNewlines).map { character in
            forbidden.contains(character) || character.unicodeScalars.contains { $0.properties.generalCategory == .control }
                ? "_" : character
        })
        while result.hasPrefix(".") { result.removeFirst() }
        result = result.trimmingCharacters(in: .whitespaces)
        if result.count > 100 { result = String(result.prefix(100)).trimmingCharacters(in: .whitespaces) }
        return result.isEmpty ? "Untitled" : result
    }

    /// Later duplicates (compared case-insensitively, as on a Mac) get ` (2)`, ` (3)` …
    public static func unique(_ names: [String]) -> [String] {
        var taken = Set<String>()
        return names.map { name in
            var candidate = name
            var number = 2
            while taken.contains(candidate.lowercased()) {
                candidate = "\(name) (\(number))"
                number += 1
            }
            taken.insert(candidate.lowercased())
            return candidate
        }
    }
}
