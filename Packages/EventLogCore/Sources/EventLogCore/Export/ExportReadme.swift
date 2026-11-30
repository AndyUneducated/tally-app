import Foundation

/// `README.md`: what the archive holds, written for a person and for an AI that gets nothing else.
/// Always English (like the JSON keys); project, field and option names are the user's own.
enum ExportReadme {
    static func text(for document: ExportDocument, csvNames: [String]) -> String {
        var out = """
        # Since export

        Data exported from **Since** (多久了), an iPhone app for logging how often things happen \
        (a headache, a haircut, a can of cola). Each time something happens the user logs an entry; \
        entries can carry optional details.

        - Exported: \(document.exportedAt)\(document.timeZone.map { " (time zone \($0))" } ?? "")
        - App version: \(document.appVersion ?? "unknown")
        - Format version: \(document.formatVersion)
        - Projects: \(document.projects.count), entries: \(document.projects.reduce(0) { $0 + $1.entries.count })

        本压缩包是“多久了 / Since”的数据导出。`data.json` 可导回 App；`csv/` 里的表格可直接用 Excel 或 Numbers 打开。

        ## Files

        | File | Contents |
        |---|---|
        | `README.md` | This description. |
        | `data.json` | All data, complete and lossless; this is the file Since imports back. Described by `schema.json`. |
        | `schema.json` | JSON Schema (draft 2020-12) for `data.json`. |
        | `csv/<project>.csv` | One table per project: one row per entry, one column per field. |

        ## Concepts

        - A **project** is one kind of event being tracked. It may be **archived** (hidden from the \
        app's home screen, data kept).
        - An **entry** is one occurrence. Its **date** is the local calendar day it happened on; all \
        statistics are based on it. Several entries can share a day.
        - An entry has a **time** only when it was logged live in the app; entries logged later for a \
        past day have no time.
        - A project's **fields** are optional details. A field left untouched on an entry is **unset**: \
        it has no value at all (not 0, not "no"). Count statistics over the entries where a field is set \
        and report that sample size. A **required** field had to be filled when logging (from when it \
        became required; older entries may lack it). A **disabled** field is no longer offered when \
        logging but its past values are kept.
        - Optional advanced settings of a project (format 1.1; absent in older files means `false`): \
        `tracksTime` (show and edit the time of day), `predictsNext` (predict the next time from the \
        median gap between days with entries), `remindsWhenOverdue` (a notification when that day has \
        passed). They only take effect while the matching switch is on in the app's Settings.

        ## Formats

        - `date`: `YYYY-MM-DD`, the local calendar day (no time zone).
        - `time`, `createdAt`, `exportedAt`: ISO 8601 date and time with milliseconds and UTC offset, \
        e.g. `2026-11-30T12:32:13.456+08:00`. `createdAt` is when the record was made in the app.
        - CSV files: RFC 4180, UTF-8 with BOM, CRLF line endings, a header row. Columns are `date`, \
        `time`, then one per field in the app's order (a field named like an earlier column gets ` (2)`). \
        An unset value is an empty cell. Numbers use `.` as decimal separator and no grouping.
        - `data.json`: keys and type names are English. An unset value is simply absent from the \
        entry's `values`; an optional attribute that is not set (e.g. `unit`, `time`) is absent. Every \
        project, field, option, entry and value has a stable UUID.

        ## Field types

        | `type` | Meaning | CSV cell | `value` in data.json |
        |---|---|---|---|
        | `number` | A measured value, with an optional unit and a number of decimals | the number | number |
        | `count` | A whole number of something (e.g. pills) | the number | number |
        | `scale` | Ordered levels named by the user (e.g. mild < medium < severe) | the level's label | array with one option id |
        | `rating` | A rating from 1 to `ratingMax` (5 or 10) | the number | number |
        | `boolean` | Yes or no | `true` / `false` | `true` / `false` |
        | `singleChoice` | One option from a list | the option's label | array with one option id |
        | `multiTag` | Any number of tags from a list | labels joined with `; ` | array of option ids |
        | `duration` | A length of time | minutes | minutes (number) |
        | `text` | A free-form note | the text | string |

        For option types, `labels` next to `value` repeats the option labels for convenience. A \
        **removed** option (`isRemoved: true`) can no longer be picked but past entries still use it.

        """
        for (project, csvName) in zip(document.projects, csvNames) {
            out += "\n" + section(for: project, csvName: csvName)
        }
        return out
    }

    private static func section(for project: ExportProject, csvName: String) -> String {
        let dates = project.entries.map(\.date)
        var out = "## \(heading(project.name))\n\n"
        out += "- Table: `\(csvName)`\n"
        out += "- Project id: `\(project.id.uuidString)`\n"
        out += "- Entries: \(project.entries.count)"
        if let first = dates.min(), let last = dates.max() { out += " (\(first) to \(last))" }
        out += "\n"
        if project.isArchived { out += "- This project is archived.\n" }
        out += project.tracksTime
            ? "- Records the time of day: entries logged live have a `time`.\n"
            : "- Shows dates only in the app (live entries still have a `time`).\n"
        if project.predictsNext {
            out += "- Predicts the next time from the median gap between days with entries (`predictsNext`)"
            out += project.remindsWhenOverdue ? " and reminds when it is overdue (`remindsWhenOverdue`).\n" : ".\n"
        }
        guard !project.fields.isEmpty else { return out + "- No fields: an entry only says that it happened.\n" }
        let columns = ExportPackage.csvHeader(for: project).dropFirst(2)
        out += "\n| Field | CSV column | Type | Details |\n|---|---|---|---|\n"
        for (field, column) in zip(project.fields, columns) {
            out += "| \(cell(field.name)) | \(cell(code(column))) | `\(field.type)` | \(cell(details(of: field))) |\n"
        }
        return out
    }

    private static func details(of field: ExportField) -> String {
        var parts: [String] = []
        // Labels in code spans, separated by " · ": a label may itself contain commas.
        let options = field.options.map { $0.isRemoved ? "\(code($0.label)) (removed)" : code($0.label) }
        switch FieldType(rawValue: field.type) {
        case .number:
            if let unit = field.unit, !unit.isEmpty { parts.append("unit: \(unit)") }
            parts.append("\(field.decimals) decimals shown")
        case .rating:
            parts.append("1 to \(field.ratingMax) (out of \(field.ratingMax))")
        case .duration:
            parts.append("in minutes")
        case .scale:
            let levels = options.indices.map { "\($0 + 1) = \(options[$0])" }
            parts.append("levels in order, lowest first: " + (levels.isEmpty ? "none" : levels.joined(separator: " · ")))
        case .singleChoice, .multiTag:
            parts.append("options: " + (options.isEmpty ? "none" : options.joined(separator: " · ")))
        case .count, .boolean, .text, nil:
            break
        }
        if field.isRequired { parts.append("required") }
        if field.isDisabled { parts.append("disabled (no longer offered; past values kept)") }
        return parts.joined(separator: "; ")
    }

    /// `text` as a Markdown code span (double backticks when it holds one).
    private static func code(_ text: String) -> String {
        text.contains("`") ? "`` \(text) ``" : "`\(text)`"
    }

    /// A user's name safe as a Markdown heading: Markdown punctuation is backslash-escaped.
    private static func heading(_ text: String) -> String {
        var out = ""
        for character in text.replacingOccurrences(of: "\n", with: " ") {
            if "\\`*_[]<>#|".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// Text safe inside a Markdown table cell.
    private static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }
}
