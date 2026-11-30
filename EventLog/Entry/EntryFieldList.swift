import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// Every active field of a saved entry, then its date (and time of day). Each change is saved at
/// once; a field the user never touches has no stored value. Shared by the entry sheet and the
/// expanded detail tray.
struct EntryFieldList: View {
    let entry: Entry
    let tint: Color
    /// A value (or the date) was saved.
    let onValueCommitted: () -> Void
    /// A touch that writes nothing: a number or text box took the keyboard, a duration's wheels
    /// were revealed.
    let onInteraction: () -> Void
    /// The entry moved to another day (after `onValueCommitted`).
    let onDateMoved: () -> Void

    @State private var inputs: [UUID: FieldInput]
    @State private var saveFailed = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.advancedFeatures) private var features

    init(
        entry: Entry, tint: Color, onValueCommitted: @escaping () -> Void = {},
        onInteraction: @escaping () -> Void = {}, onDateMoved: @escaping () -> Void = {}
    ) {
        self.entry = entry
        self.tint = tint
        self.onValueCommitted = onValueCommitted
        self.onInteraction = onInteraction
        self.onDateMoved = onDateMoved
        _inputs = State(initialValue: EntryFieldWriter.storedInputs(of: entry))
    }

    private var fields: [FieldDefinition] {
        guard EntryFieldWriter.isAlive(entry), let context = entry.modelContext, let project = entry.project else { return [] }
        return ProjectService(context: context).activeFields(of: project)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(fields) { field in
                FieldSection(field: field, value: EntryFieldWriter.binding(
                    for: field, in: entry, inputs: $inputs,
                    onSaved: onValueCommitted, onFailed: { saveFailed = true }))
            }
            dateBox
        }
        .environment(\.projectTint, tint)
        .environment(\.fieldInteraction, FieldInteractionAction(action: onInteraction))
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            onInteraction()
        }
        .couldNotSaveAlert(isPresented: $saveFailed)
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
            if EntryFieldWriter.isAlive(entry), features.showsTime(tracksTime: entry.project?.tracksTime == true) {
                Divider()
                labeledRow("Time") {
                    if entry.occurredAt != nil {
                        DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .accessibilityIdentifier("entry-time")
                    } else {
                        // Logged for a past day without a time: one can be added.
                        Button("Add time") { setTime(.now) }
                            .buttonStyle(.textTarget)
                            .accessibilityIdentifier("entry-add-time")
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

    /// The hour and minute of `occurredAt`; a new value keeps the entry's day (Precise time).
    private var timeBinding: Binding<Date> {
        Binding(get: { entry.occurredAt ?? .now }, set: setTime)
    }

    private func setTime(_ date: Date) {
        guard EntryFieldWriter.isAlive(entry), let context = entry.modelContext else { return }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        do {
            try EntryService(context: context).setTime(of: entry, hour: parts.hour ?? 0, minute: parts.minute ?? 0)
            onValueCommitted()
        } catch {
            saveFailed = true
        }
    }

    /// Today shows as "now" so the picker's upper bound never excludes the selection.
    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                guard EntryFieldWriter.isAlive(entry) else { return .now }
                let day = entry.day
                if day == LocalDay.today() { return .now }
                return Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
            },
            set: { new in
                let day = LocalDay(date: new)
                guard EntryFieldWriter.isAlive(entry), day != entry.day, let context = entry.modelContext else { return }
                // Under Precise time the time of day moves along with the day.
                let kept = features.showsTime(tracksTime: entry.project?.tracksTime == true) ? entry.occurredAt : nil
                do {
                    let service = EntryService(context: context)
                    try service.move(entry, to: day)
                    if let kept {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: kept)
                        try? service.setTime(of: entry, hour: parts.hour ?? 0, minute: parts.minute ?? 0)
                    }
                    onValueCommitted()
                    onDateMoved()
                } catch {
                    saveFailed = true
                }
            })
    }
}

/// How a control's value reaches a saved entry: the entry sheet, the expanded tray and the
/// collapsed tray's one field all write through here, so the rules are the same everywhere.
@MainActor
enum EntryFieldWriter {
    /// False once the entry has been deleted (undo, delete): late writes from disappearing
    /// controls must never touch a dead model.
    static func isAlive(_ entry: Entry) -> Bool {
        entry.modelContext != nil && !entry.isDeleted
    }

    /// What is stored for every active field, keyed by field.
    static func storedInputs(of entry: Entry) -> [UUID: FieldInput] {
        guard isAlive(entry), let context = entry.modelContext, let project = entry.project else { return [:] }
        let entries = EntryService(context: context)
        var stored: [UUID: FieldInput] = [:]
        for field in ProjectService(context: context).activeFields(of: project) {
            stored[field.id] = entries.input(for: field, in: entry)
        }
        return stored
    }

    /// A control's binding: shows `inputs[field.id]`; a different value is saved at once, then
    /// `onSaved` runs. A refused save shows what is stored again (so the refused value is not
    /// displayed as saved, and choosing it once more is not skipped as "unchanged"), then
    /// `onFailed` runs.
    static func binding(
        for field: FieldDefinition, in entry: Entry, inputs: Binding<[UUID: FieldInput]>,
        onSaved: @escaping () -> Void, onFailed: @escaping () -> Void
    ) -> Binding<FieldInput?> {
        Binding(
            get: { inputs.wrappedValue[field.id] },
            set: { new in
                guard isAlive(entry), let context = entry.modelContext else { return }
                guard inputs.wrappedValue[field.id] != new else { return }
                inputs.wrappedValue[field.id] = new
                let service = EntryService(context: context)
                do {
                    try service.setValue(new, for: field, in: entry)
                    onSaved()
                } catch {
                    inputs.wrappedValue[field.id] = service.input(for: field, in: entry)
                    onFailed()
                }
            })
    }
}

/// Told when a field control is used in a way that writes nothing yet (a duration's "Set").
struct FieldInteractionAction {
    let action: () -> Void
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var fieldInteraction = FieldInteractionAction(action: {})
}
