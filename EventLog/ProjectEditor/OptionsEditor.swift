import EventLogCore
import SwiftUI

/// The option list of a scale, single-choice or multiple-choice field: add, rename, remove, and
/// (scale only, until it has entries) reorder. Sections for use inside a `List`.
struct OptionsEditor: View {
    @Binding var field: DraftField
    @Binding var editMode: EditMode
    @State private var newLabel = ""
    @FocusState private var addFocused: Bool

    private var isScale: Bool { field.type == .scale }

    var body: some View {
        Section {
            ForEach(field.liveOptions) { option in
                OptionRow(option: option) { field.renameOption(id: option.id, to: $0) }
                    .listRowBackground(Theme.tile)
            }
            .onMove(perform: field.canReorderOptions ? { field.moveOptions(fromOffsets: $0, toOffset: $1) } : nil)
            .onDelete { offsets in
                let live = field.liveOptions
                for index in offsets { field.removeOption(id: live[index].id) }
            }
            TextField("Add option", text: $newLabel)
                .focused($addFocused)
                .submitLabel(.next)
                .onSubmit { add() }
                // Typed text is an option as soon as the user moves on (another row, Back, the
                // keyboard dismissed), not only after Return.
                .onChange(of: addFocused) { _, isFocused in if !isFocused { addPending() } }
                .onDisappear { addPending() }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("option-input")
        } header: {
            HStack {
                Text(isScale ? "Levels" : "Options")
                Spacer()
                if field.canReorderOptions, field.liveOptions.count > 1 {
                    Button(editMode.isEditing ? "Done" : "Reorder") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .textCase(nil)
                    .buttonStyle(.textTarget)
                    .accessibilityIdentifier("options-reorder")
                }
            }
        } footer: {
            if isScale {
                Text(field.hasData
                     ? "Removed levels stay visible in history."
                     : "The order is the level: the first is the lowest.")
            }
        }
    }

    private func add() {
        field.addOption(label: newLabel)
        newLabel = ""
        addFocused = true
    }

    /// Keeps text that was typed but not submitted. A refused label (a duplicate) stays in the box.
    private func addPending() {
        guard !newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if field.addOption(label: newLabel) { newLabel = "" }
    }
}

private struct OptionRow: View {
    let option: DraftOption
    /// Returns false when the new label is refused (blank, or already used).
    let commit: (String) -> Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Option", text: $text)
            .focused($focused)
            .submitLabel(.done)
            .onSubmit(finish)
            .onChange(of: focused) { _, isFocused in if !isFocused { finish() } }
            .onChange(of: option.label) { _, label in text = label }
            .onAppear { text = option.label }
            .onDisappear(perform: finish)   // Back while renaming keeps the new name
            .accessibilityIdentifier("option-\(option.label)")
    }

    private func finish() {
        guard text != option.label else { return }
        if !commit(text) { text = option.label }
    }
}
