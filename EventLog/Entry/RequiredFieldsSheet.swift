import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// Shown before logging a project that has required fields. Nothing is created until every
/// required field is filled and "Done" is tapped; cancelling creates nothing.
/// With a `day` the entry is a back-filled one on that day (no time of day); without, it is now.
struct RequiredFieldsSheet: View {
    let project: Project
    let day: LocalDay?
    let onDone: (Entry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var inputs: [UUID: FieldInput] = [:]
    @State private var saveFailed = false
    @State private var invalidNumbers: Set<UUID> = []

    init(project: Project, day: LocalDay? = nil, onDone: @escaping (Entry) -> Void) {
        self.project = project
        self.day = day
        self.onDone = onDone
    }

    private var requiredFields: [FieldDefinition] {
        guard let context = project.modelContext else { return [] }
        return EntryService(context: context).requiredFields(of: project)
    }

    private var isComplete: Bool {
        invalidNumbers.isEmpty && requiredFields.allSatisfy { inputs[$0.id] != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(requiredFields) { field in
                        FieldSection(field: field, value: binding(for: field))
                    }
                }
                .padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            .onPreferenceChange(InvalidNumberFields.self) { invalidNumbers = $0 }
            .background(Theme.background)
            .navigationTitle(Text(verbatim: project.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("required-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: finish)
                        .disabled(!isComplete)
                        .accessibilityIdentifier("required-done")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { endEditing() }
                        .accessibilityIdentifier("keyboard-done")
                }
            }
        }
        .alert("Couldn't save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func binding(for field: FieldDefinition) -> Binding<FieldInput?> {
        Binding(
            get: { inputs[field.id] },
            set: { inputs[field.id] = $0 })
    }

    private func finish() {
        endEditing()
        guard isComplete, let context = project.modelContext else { return }
        do {
            let entry = try EntryService(context: context).log(project, on: day, values: inputs)
            dismiss()
            onDone(entry)
        } catch {
            saveFailed = true
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
