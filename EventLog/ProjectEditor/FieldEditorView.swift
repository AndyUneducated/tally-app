import EventLogCore
import SwiftUI

/// One field of the project editor. Edits the draft only; the project editor's "Done" writes it
/// (the page itself says nothing about it: going back keeps the edits in the draft).
struct FieldEditorView: View {
    @Binding var field: DraftField
    /// Called after this page has closed, when the user confirms "Delete detail".
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var deleteRequested = false

    var body: some View {
        List {
            Section("Name") {
                TextField("Name", text: $field.name)
                    .accessibilityIdentifier("field-name")
                    .listRowBackground(Theme.tile)
            }
            Section {
                Toggle("Required", isOn: $field.isRequired)
                    .accessibilityIdentifier("field-required")
                    .listRowBackground(Theme.tile)
            }
            typeSection
            configuration
            Section {
                Toggle("Hide this detail", isOn: $field.isDisabled)
                    .accessibilityIdentifier("field-disabled")
                    .listRowBackground(Theme.tile)
            }
            Section {
                Button("Delete detail", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("field-delete")
                    .listRowBackground(Theme.tile)
            }
        }
        // Reorderable options always show their drag handles: no separate "Reorder" step.
        .environment(\.editMode, .constant(field.canReorderOptions ? .active : .inactive))
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(Text(verbatim: field.name))
        .navigationBarTitleDisplayMode(.inline)
        .alert(field.deleteTitle, isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { deleteRequested = true; dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            field.deleteMessage
        }
        .onDisappear { if deleteRequested { onDelete() } }
    }

    // MARK: - Sections

    private var typeSection: some View {
        Section {
            if field.canChangeType {
                Picker("Type", selection: Binding(get: { field.type }, set: { field.setType($0) })) {
                    ForEach(FieldType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("field-type")
                .listRowBackground(Theme.tile)
            } else {
                // Entries exist: the type is shown, not offered.
                LabeledContent {
                    Text(field.type.title).foregroundStyle(Theme.textMuted)
                } label: {
                    Text("Type")
                }
                .accessibilityIdentifier("field-type-locked")
                .listRowBackground(Theme.tile)
            }
        }
    }

    @ViewBuilder private var configuration: some View {
        switch field.type {
        case .number:
            Section {
                TextField("Unit", text: $field.unit, prompt: Text("Optional"))
                    .accessibilityIdentifier("field-unit")
                    .listRowBackground(Theme.tile)
                Stepper(value: $field.decimals, in: 0...3) {
                    HStack {
                        Text("Decimal places")
                        Spacer()
                        Text("\(field.decimals)").scaledFont(17, design: .monospaced).foregroundStyle(Theme.textSecondary)
                            .accessibilityIdentifier("field-decimals")
                    }
                }
                .accessibilityIdentifier("field-decimals-stepper")
                .listRowBackground(Theme.tile)
            }
        case .rating:
            Section {
                if field.canChangeRatingMax {
                    Picker("Maximum", selection: Binding(get: { field.ratingMax }, set: { field.setRatingMax($0) })) {
                        Text(verbatim: "5").tag(5)
                        Text(verbatim: "10").tag(10)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("field-rating-max")
                    .listRowBackground(Theme.tile)
                } else {
                    LabeledContent {
                        Text(verbatim: "\(field.ratingMax)").monospacedDigit().foregroundStyle(Theme.textMuted)
                    } label: {
                        Text("Maximum")
                    }
                    .accessibilityIdentifier("field-rating-max-locked")
                    .listRowBackground(Theme.tile)
                }
            }
        case .scale, .singleChoice, .multiTag:
            OptionsEditor(field: $field)
        case .count, .boolean, .duration, .text:
            EmptyView()
        }
    }
}

extension DraftField {
    /// "Delete “Pills”?"
    var deleteTitle: Text { Text("Delete “\(name)”?") }

    /// Says what deleting erases: a detail with entries loses its value in each of them (the
    /// entries stay); hiding it is the way to keep them.
    var deleteMessage: Text {
        entryCount > 0
            ? Text("Its value will be erased from \(entryCount) entries. The entries themselves stay. To keep the values, hide the detail instead.")
            : Text("This can't be undone.")
    }
}
