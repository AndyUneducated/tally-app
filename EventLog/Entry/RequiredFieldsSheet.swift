import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// Shown before logging a project that has required fields. Nothing is created until every
/// required field is filled and "Log" is tapped; cancelling creates nothing. The sheet is as tall
/// as its fields, and a first field that is typed into gets the keyboard at once.
/// With a `day` the entry is a back-filled one on that day (no time of day); without, it is now.
struct RequiredFieldsSheet: View {
    let project: Project
    let day: LocalDay?
    let onDone: (Entry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var inputs: [UUID: FieldInput] = [:]
    @State private var saveFailed = false
    @State private var invalidNumbers: Set<UUID> = []
    /// Height of the fields, measured; the sheet's detent follows it.
    @State private var contentHeight: CGFloat?

    init(project: Project, day: LocalDay? = nil, onDone: @escaping (Entry) -> Void) {
        self.project = project
        self.day = day
        self.onDone = onDone
    }

    private var requiredFields: [FieldDefinition] {
        guard let context = project.modelContext else { return [] }
        return EntryService(context: context).requiredFields(of: project)
    }

    private var autofocusID: UUID? {
        guard let context = project.modelContext else { return nil }
        return EntryService(context: context).autofocusField(of: project)?.id
    }

    /// The fields plus room for the navigation bar and the grabber.
    /// When the keyboard comes up at once, the system's medium detent: a custom-height sheet and
    /// the keyboard re-lay each other out without end.
    private var fittedDetent: PresentationDetent {
        guard autofocusID == nil else { return .medium }
        return contentHeight.map { .height($0 + 72) } ?? .medium
    }

    private var isComplete: Bool {
        invalidNumbers.isEmpty && requiredFields.allSatisfy { inputs[$0.id] != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(requiredFields) { field in
                        FieldSection(field: field, value: binding(for: field), autofocus: field.id == autofocusID)
                    }
                }
                .padding(14)
                .environment(\.projectTint, Theme.projectColor(project.colorIndex))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
                    // Whole points, ignoring sub-2 pt changes, so the detent cannot chase its own
                    // re-layout.
                    let height = measured.rounded(.up)
                    if contentHeight.map({ abs(height - $0) >= 2 }) ?? (height > 0) { contentHeight = height }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onPreferenceChange(InvalidNumberFields.self) { invalidNumbers = $0 }
            .background(Theme.background)
            .navigationTitle(Text("Log \(project.name)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("required-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log", action: finish)
                        .buttonStyle(.primary)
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
        .presentationDetents([fittedDetent, .large])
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
