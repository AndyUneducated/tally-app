import EventLogCore
import SwiftUI

/// New project (`project == nil`) or edit an existing one. Everything is edited in a
/// `ProjectDraft` and written only when "Done" is tapped; "Cancel" just closes, for a new project
/// and an existing one alike.
struct ProjectEditorView: View {
    let project: Project?
    let model: HomeModel
    /// Opens the project's history and statistics (from the home screen's editor only; the detail
    /// page's editor has no such row, its page is right under it).
    let onShowDetails: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProjectDraft
    @State private var choosingType = false
    @State private var newFieldType: FieldType?
    @State private var isNamingField = false
    @State private var newFieldName = ""
    @State private var saveFailed = false
    /// The open field page. A plain button pushes it: a NavigationLink row does not respond while
    /// the list is in edit mode (which it always is, for the drag handles).
    @State private var path: [UUID] = []
    /// A detail with entries waiting for the delete confirmation.
    @State private var deleting: DraftField?
    @State private var confirmingDiscard = false
    /// "Discard changes?" was asked on the way to the detail page, not by Cancel.
    @State private var discardOpensDetails = false
    @FocusState private var nameFocused: Bool

    init(project: Project?, model: HomeModel, onShowDetails: (() -> Void)? = nil) {
        self.project = project
        self.model = model
        self.onShowDetails = onShowDetails
        _draft = State(initialValue: project.map { model.draft(for: $0) } ?? model.newDraft())
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Name") {
                    TextField("Name", text: $draft.name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("editor-name")
                        .listRowBackground(Theme.tile)
                }
                if project != nil, onShowDetails != nil {
                    Section {
                        Button(action: showDetails) {
                            HStack {
                                Label("History & statistics", systemImage: "chart.bar.xaxis")
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .scaledFont(13, weight: .semibold, relativeTo: .footnote)
                                    .foregroundStyle(Theme.textMuted)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("editor-details")
                        .listRowBackground(Theme.tile)
                    }
                }
                fieldsSection
                ProjectAppearanceSection(colorIndex: $draft.colorIndex) {
                    ProjectAdvancedRows(draft: $draft, model: model)
                }
            }
            // Details always show their drag handles (and a delete control where deleting is allowed).
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(Text(project == nil ? "New project" : "Edit project"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel).accessibilityIdentifier("editor-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .disabled(!draft.canSave)
                        .accessibilityIdentifier("editor-done")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let field = draft.fields.first(where: { $0.id == id }) {
                    FieldEditorView(
                        field: Binding(get: { draft.fields.first { $0.id == id } ?? field }, set: { draft.update($0) }),
                        onDelete: { draft.removeField(id: id) })
                }
            }
        }
        .sheet(isPresented: $choosingType, onDismiss: askForFieldName) {
            FieldTypePicker { type in newFieldType = type; choosingType = false }
        }
        .alert("New detail", isPresented: $isNamingField) {
            TextField("Detail name", text: $newFieldName)
            Button("Add") { if let type = newFieldType { draft.addField(name: newFieldName, type: type) } }
                .disabled(newFieldName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert(deleting?.deleteTitle ?? Text(verbatim: ""), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { field in
            Button("Delete", role: .destructive) { draft.removeField(id: field.id) }
            Button("Cancel", role: .cancel) {}
        } message: { field in
            field.deleteMessage
        }
        .interactiveDismissDisabled(draft.isDirty)
        .alert("Discard changes?", isPresented: $confirmingDiscard) {
            Button("Discard", role: .destructive) {
                dismiss()
                if discardOpensDetails { onShowDetails?() }
            }
            Button("Keep editing", role: .cancel) { discardOpensDetails = false }
        }
        .alert("Couldn't save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
        .task { if project == nil { nameFocused = true } }
    }

    // MARK: - Fields

    private var fieldsSection: some View {
        Section {
            ForEach(draft.fields) { field in
                Button { path.append(field.id) } label: {
                    HStack {
                        FieldRow(field: field, tint: Theme.projectColor(draft.colorIndex))
                        Image(systemName: "chevron.right")
                            .scaledFont(13, weight: .semibold, relativeTo: .footnote)
                            .foregroundStyle(Theme.textMuted)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                    .listRowBackground(Theme.tile)
                    .accessibilityIdentifier("field-\(field.name)")
            }
            .onMove { draft.moveFields(fromOffsets: $0, toOffset: $1) }
            .onDelete { offsets in
                // One row at a time (the minus button); a detail with entries asks first.
                guard let index = offsets.first else { return }
                let field = draft.fields[index]
                if field.entryCount > 0 { deleting = field } else { draft.removeField(id: field.id) }
            }
            Button { choosingType = true } label: {
                Label("Add detail", systemImage: "plus")
            }
            .accessibilityIdentifier("add-field")
            .listRowBackground(Theme.tile)
        } header: {
            Text("Details")
        }
    }

    /// Runs when the type sheet has closed: a chosen type leads to the name prompt.
    private func askForFieldName() {
        guard newFieldType != nil else { return }
        newFieldName = ""
        isNamingField = true
    }

    private func cancel() {
        discardOpensDetails = false
        if draft.isDirty { confirmingDiscard = true } else { dismiss() }
    }

    /// Unsaved edits are asked about first, as on Cancel.
    private func showDetails() {
        if draft.isDirty {
            discardOpensDetails = true
            confirmingDiscard = true
        } else {
            dismiss()
            onShowDetails?()
        }
    }

    private func save() {
        if model.save(draft) { dismiss() } else { saveFailed = true }
    }
}

private struct FieldRow: View {
    let field: DraftField
    /// The project's color, for the required mark.
    let tint: Color
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility text sizes the type sits under the name instead of squeezing it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if field.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Add a name").foregroundStyle(Theme.danger)
                } else {
                    Text(verbatim: field.name).foregroundStyle(field.isDisabled ? Theme.textMuted : Theme.textPrimary)
                }
                if field.isRequired {
                    // A small asterisk in the project's color, the usual mark for "must be filled".
                    Image(systemName: "asterisk")
                        .scaledFont(10, weight: .bold, relativeTo: .caption2)
                        .foregroundStyle(field.isDisabled ? Theme.textMuted : tint)
                        .accessibilityLabel(Text("Required"))
                        .accessibilityIdentifier("field-required-mark")
                }
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            Text(detail)
                .scaledFont(14, relativeTo: .subheadline)
                .foregroundStyle(Theme.textMuted)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
        }
    }

    private var detail: String {
        var parts = [String(localized: field.type.title)]
        if field.type == .number, !field.unit.isEmpty { parts.append(field.unit) }
        if field.isDisabled { parts.append(String(localized: "Hidden")) }
        return parts.joined(separator: " · ")
    }
}
