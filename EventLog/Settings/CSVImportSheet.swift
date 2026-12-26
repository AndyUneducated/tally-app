import EventLogCore
import SwiftUI

/// A plain CSV into a project: pick the project (or a new one), the date column, and what each
/// other column becomes. The preview counts what would be imported and lists rows that would be
/// skipped; Import writes it all in one save.
struct CSVImportSheet: View {
    let table: CSVTable
    let suggestedName: String
    let transfer: DataTransfer
    let onDone: (TransferState.Message?) -> Void

    /// A column's choice in the picker. A new field takes the column's name and inferred type.
    enum Choice: Hashable {
        case ignore, time, newField
        case field(UUID)
    }

    @State private var projects: [Project] = []
    /// nil: a new project.
    @State private var targetID: UUID?
    @State private var newName = ""
    @State private var dateColumn = 0
    @State private var choices: [Int: Choice] = [:]
    /// The type of each column that becomes a new field (inferred, changeable).
    @State private var newTypes: [Int: FieldType] = [:]
    @State private var skipsDuplicates = true
    @State private var preview: CSVImportResult?
    /// The plan `preview` is of; Import waits until it is the current one.
    @State private var previewedPlan: CSVImportPlan?
    @State private var isImporting = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                projectSection
                Section {
                    Picker("Date", selection: $dateColumn) {
                        ForEach(table.header.indices, id: \.self) { Text(verbatim: table.header[$0]).tag($0) }
                    }
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("csv-date-column")
                } header: {
                    Text("Date column")
                } footer: {
                    Text("Dates like 2026-11-30, 2026/11/30 or 2026-11-30T08:15:00+08:00.")
                }
                Section("Columns") {
                    ForEach(table.header.indices.filter { $0 != dateColumn }, id: \.self) { column in
                        columnPicker(column)
                    }
                }
                previewSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Import CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: runImport)
                        .disabled((preview?.importedRows ?? 0) == 0 || previewedPlan != plan || (targetID == nil && trimmedName.isEmpty))
                        .accessibilityIdentifier("import-confirm")
                }
            }
            .alert("Couldn't import", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
        }
        .busyOverlay(isImporting)
        .presentationDetents([.large])
        .onAppear(perform: setUp)
        .task(id: plan) { await updatePreview() }
        .onChange(of: targetID) { resetChoices() }
        .onChange(of: dateColumn) { resetChoices() }
    }

    private var projectSection: some View {
        Section("Project") {
            Picker("Import into", selection: $targetID) {
                Text("New project").tag(UUID?.none)
                ForEach(projects) { project in
                    Text(verbatim: project.name).tag(Optional(project.id))
                }
            }
            .listRowBackground(Theme.tile)
            .accessibilityIdentifier("csv-target")
            if targetID == nil {
                TextField("Project name", text: $newName)
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("csv-new-name")
            }
        }
    }

    @ViewBuilder private func columnPicker(_ column: Int) -> some View {
        let sample = table.values(in: column).first
        // A field another column already goes to is not offered: one field takes one column.
        let taken = Set(choices.compactMap { key, choice -> UUID? in
            if key != column, key != dateColumn, case .field(let id) = choice { return id }
            return nil
        })
        Picker(selection: Binding(get: { choices[column] ?? .ignore }, set: { choices[column] = $0 })) {
            Text("Ignore").tag(Choice.ignore)
            if table.values(in: column).allSatisfy({ CSVDate.parse($0)?.time != nil }) {
                Text("Time of day").tag(Choice.time)
            }
            Text("New detail").tag(Choice.newField)
            ForEach(targetFields.filter { !taken.contains($0.id) }) { field in
                Text(verbatim: field.name).tag(Choice.field(field.id))
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: table.header[column]).foregroundStyle(Theme.textPrimary)
                if let sample {
                    Text(verbatim: sample)
                        .scaledFont(13, relativeTo: .footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .listRowBackground(Theme.tile)
        if choices[column] == .newField {
            Picker("Detail type", selection: Binding(get: { newType(column) }, set: { newTypes[column] = $0 })) {
                // No scale: a new field has no levels for the cells to match (single choice takes them).
                ForEach(FieldType.allCases.filter { $0 != .scale }, id: \.self) { Text($0.title).tag($0) }
            }
            .listRowBackground(Theme.tile)
            .accessibilityIdentifier("csv-type-\(column)")
        }
    }

    private func newType(_ column: Int) -> FieldType {
        newTypes[column] ?? table.inferredType(of: column) ?? .text
    }

    @ViewBuilder private var previewSection: some View {
        if let preview {
            Section {
                Text("Rows to import: \(preview.importedRows)")
                    .foregroundStyle(Theme.textPrimary)
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("csv-preview-count")
                if preview.duplicates > 0 {
                    Toggle(isOn: $skipsDuplicates) {
                        Text("Skip rows already in the project")
                        Text("\(preview.duplicates) found: same day, time and details.")
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("csv-skip-duplicates")
                }
                ForEach(Array(preview.skipped.prefix(50).enumerated()), id: \.offset) { _, row in
                    Text(verbatim: Self.describe(row))
                        .scaledFont(14, relativeTo: .subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .listRowBackground(Theme.tile)
                }
                if preview.skipped.count > 50 {
                    Text("And \(preview.skipped.count - 50) more skipped rows.")
                        .foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.tile)
                }
            } header: {
                Text("Preview")
            } footer: {
                if !preview.skipped.isEmpty {
                    Text("Rows skipped: \(preview.skipped.count). They are left out; the other rows are imported.")
                }
            }
        }
    }

    // MARK: - State

    private var trimmedName: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var targetFields: [FieldDefinition] {
        guard let targetID, let project = projects.first(where: { $0.id == targetID }) else { return [] }
        return (project.fields ?? []).filter { !$0.isDisabled }.sorted { $0.sortIndex < $1.sortIndex }
    }

    private var plan: CSVImportPlan {
        let columns: [CSVImportPlan.Column] = table.header.indices.map { column in
            switch choices[column] ?? .ignore {
            case .ignore: .ignore
            case .time: .time
            case .field(let id): .field(id)
            case .newField: .newField(name: table.header[column], type: newType(column))
            }
        }
        return CSVImportPlan(target: targetID.map(CSVImportPlan.Target.existing) ?? .newProject(name: trimmedName.isEmpty ? "-" : trimmedName),
                             dateColumn: dateColumn, columns: columns, skipsDuplicates: skipsDuplicates)
    }

    private func setUp() {
        projects = transfer.allProjects()
        newName = suggestedName
        dateColumn = table.suggestedDateColumn ?? 0
        resetChoices()
    }

    /// The suggested mapping for the current project and date column.
    private func resetChoices() {
        let target: CSVImportPlan.Target = targetID.map(CSVImportPlan.Target.existing) ?? .newProject(name: "-")
        let suggested = CSVImportPlan.suggested(for: table, target: target, fields: targetFields)
        var next: [Int: Choice] = [:]
        for column in table.header.indices where column != dateColumn {
            switch suggested.columns[column] {
            case .ignore:
                // The column the date was guessed in, now an ordinary column.
                next[column] = column == suggested.dateColumn && table.inferredType(of: column) != nil ? .newField : .ignore
            case .time: next[column] = .time
            case .field(let id): next[column] = .field(id)
            case .newField(_, let type):
                next[column] = .newField
                newTypes[column] = type
            }
        }
        choices = next
    }

    private func updatePreview() async {
        let plan = plan
        // Typing a name or changing several columns: only the last state is worth counting.
        if preview != nil { try? await Task.sleep(for: .milliseconds(150)) }
        guard !Task.isCancelled else { return }
        let next = try? await transfer.previewCSV(table, plan: plan)
        guard !Task.isCancelled else { return }
        preview = next
        previewedPlan = plan
    }

    private func runImport() {
        guard !isImporting else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let result = try await transfer.importCSV(table, plan: plan)
                var text = String(localized: "Rows imported: \(result.importedRows).")
                if !result.skipped.isEmpty { text += " " + String(localized: "Rows skipped: \(result.skipped.count).") }
                onDone(TransferState.Message(title: "Import complete", text: text))
            } catch {
                failure = String(localized: DataTransfer.message(for: error))
            }
        }
    }

    /// "Line 12: date not recognized (“yesterday”)" and the like.
    static func describe(_ row: CSVSkippedRow) -> String {
        let line = row.line
        switch row.problem {
        case .dateNotRecognised(let value): return String(localized: "Line \(line): date not recognized (“\(value)”)")
        case .timeNotRecognised(let value): return String(localized: "Line \(line): time not recognized (“\(value)”)")
        case .notANumber(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” isn't a number")
        case .notAWholeNumber(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” isn't a whole number")
        case .notADuration(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” isn't a number of minutes")
        case .notYesOrNo(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” isn't yes or no")
        case .outOfRange(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” is out of range")
        case .unknownLevel(let column, let value): return String(localized: "Line \(line), \(column): “\(value)” isn't one of the levels")
        case .unmatchedQuote: return String(localized: "Line \(line): a quote is never closed")
        }
    }
}
