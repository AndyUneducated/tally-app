import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// All of an entry's fields, its date, and delete. Every change is saved at once; "Done" only
/// closes the sheet. A field the user never touches has no stored value.
struct EntrySheet: View {
    let entry: Entry
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var saveFailed = false
    @State private var detent: PresentationDetent

    init(entry: Entry) {
        self.entry = entry
        let medium = EntrySheetSizing.startsAtMedium(activeFieldCount: Self.activeFieldCount(entry))
        _detent = State(initialValue: medium ? .medium : .large)
    }

    private static func activeFieldCount(_ entry: Entry) -> Int {
        guard let context = entry.modelContext, let project = entry.project else { return 0 }
        return ProjectService(context: context).activeFields(of: project).count
    }

    private var tint: Color { Theme.projectColor(entry.project?.colorIndex ?? 0) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if Self.activeFieldCount(entry) > 0 {   // nothing is optional on a sheet with only the date
                        Text("Optional · Saved automatically")
                            .scaledFont(13, relativeTo: .footnote)
                            .foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("entry-subtitle")
                    }
                    EntryFieldList(entry: entry, tint: tint)
                    Button("Delete entry", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .cardBackground()
                        .accessibilityIdentifier("entry-delete")
                }
                .padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(Text(verbatim: entry.project?.name ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // The sheet's one primary action.
                    Button("Done") { endEditing(); dismiss() }
                        .buttonStyle(.primary)
                        .accessibilityIdentifier("entry-done")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { endEditing() }
                        .accessibilityIdentifier("keyboard-done")
                }
            }
        }
        .alert("Delete this entry?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert("Couldn't save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
    }

    private func delete() {
        guard let context = entry.modelContext else { return }
        do {
            try EntryService(context: context).delete(entry)
            dismiss()
        } catch {
            saveFailed = true
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
