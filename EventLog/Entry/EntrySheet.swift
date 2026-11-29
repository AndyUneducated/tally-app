import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// All of an entry's fields, its date, and delete. Every change is saved at once; "Done" only
/// closes the sheet. A field the user never touches has no stored value.
struct EntrySheet: View {
    let entry: Entry
    @Environment(\.dismiss) private var dismiss
    @State private var inputs: [UUID: FieldInput] = [:]
    @State private var confirmingDelete = false
    @State private var saveFailed = false
    /// Set before deleting so late writes from disappearing controls never touch a dead model.
    @State private var isDeleted = false
    @State private var detent: PresentationDetent
    @Environment(\.dynamicTypeSize) private var typeSize

    init(entry: Entry) {
        self.entry = entry
        var initial: [UUID: FieldInput] = [:]
        if let context = entry.modelContext, let project = entry.project {
            let entries = EntryService(context: context)
            for field in ProjectService(context: context).activeFields(of: project) {
                initial[field.id] = entries.input(for: field, in: entry)
            }
        }
        _inputs = State(initialValue: initial)
        let medium = EntrySheetSizing.startsAtMedium(activeFieldCount: Self.activeFieldCount(entry))
        _detent = State(initialValue: medium ? .medium : .large)
    }

    private static func activeFieldCount(_ entry: Entry) -> Int {
        guard let context = entry.modelContext, let project = entry.project else { return 0 }
        return ProjectService(context: context).activeFields(of: project).count
    }

    private var tint: Color { Theme.projectColor(entry.project?.colorIndex ?? 0) }

    private var fields: [FieldDefinition] {
        guard let context = entry.modelContext, let project = entry.project else { return [] }
        return ProjectService(context: context).activeFields(of: project)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !fields.isEmpty {   // nothing is optional on a sheet with only the date
                        Text("Optional · Saved automatically")
                            .scaledFont(13, relativeTo: .footnote)
                            .foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("entry-subtitle")
                    }
                    ForEach(fields) { field in
                        FieldSection(field: field, value: binding(for: field))
                    }
                    dateBox
                    Button("Delete entry", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .cardBackground()
                        .accessibilityIdentifier("entry-delete")
                }
                .padding(14)
                .environment(\.projectTint, tint)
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

    /// Date (and time of day when the project tracks it). At accessibility text sizes each label
    /// sits above its value, and the date control's text is capped so it stays a control.
    private var dateBox: some View {
        VStack(spacing: 0) {
            labeledRow("Date") {
                DatePicker("Date", selection: dateBinding, in: ...Date.now, displayedComponents: .date)
                    .labelsHidden()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityIdentifier("entry-date")
            }
            if entry.project?.tracksTime == true {
                Divider()
                labeledRow("Time") {
                    if let time = entry.occurredAt {
                        Text(time, format: .dateTime.hour().minute()).monospacedDigit()
                    } else {
                        Text(verbatim: "–").foregroundStyle(Theme.textMuted)
                    }
                }
            }
        }
        .scaledFont(15)
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 12)
        .cardBackground()
    }

    private func labeledRow<Value: View>(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout())
        return layout {
            Text(label)
            if !typeSize.isAccessibilitySize { Spacer() }
            value()
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
    }

    // MARK: - Saving

    private func binding(for field: FieldDefinition) -> Binding<FieldInput?> {
        Binding(
            get: { inputs[field.id] },
            set: { new in
                guard !isDeleted, let context = entry.modelContext else { return }
                guard inputs[field.id] != new else { return }
                inputs[field.id] = new
                let service = EntryService(context: context)
                do {
                    try service.setValue(new, for: field, in: entry)
                } catch {
                    // Show what is stored again, so the refused value is not displayed as saved
                    // and choosing it once more is not skipped as "unchanged".
                    inputs[field.id] = service.input(for: field, in: entry)
                    saveFailed = true
                }
            })
    }

    /// Today shows as "now" so the picker's upper bound never excludes the selection.
    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                let day = entry.day
                if day == LocalDay.today() { return .now }
                return Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
            },
            set: { new in
                let day = LocalDay(date: new)
                guard !isDeleted, day != entry.day, let context = entry.modelContext else { return }
                do { try EntryService(context: context).move(entry, to: day) } catch { saveFailed = true }
            })
    }

    private func delete() {
        guard let context = entry.modelContext else { return }
        isDeleted = true
        do {
            try EntryService(context: context).delete(entry)
            dismiss()
        } catch {
            isDeleted = false
            saveFailed = true
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
