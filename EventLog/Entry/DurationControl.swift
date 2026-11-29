import EventLogCore
import SwiftData
import SwiftUI

/// Duration in hours and minutes, stored as minutes. Unset shows only "None" and "Set"; "Set" reveals
/// the wheels at 0h 0m without writing anything, and a value is written once they leave 0h 0m.
/// "Clear" unsets it and hides the wheels again. See `DurationEntry`.
struct DurationControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    @State private var entry: DurationEntry
    @Environment(\.fieldInteraction) private var fieldInteraction
    @Environment(\.durationToReveal) private var durationToReveal

    init(field: FieldDefinition, value: Binding<FieldInput?>) {
        self.field = field
        _value = value
        var stored: Double?
        if case .number(let number)? = value.wrappedValue { stored = number }
        _entry = State(initialValue: DurationEntry(stored: stored))
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if value == nil {
                    Text("unset.placeholder")
                        .scaledFont(17)
                        .foregroundStyle(Theme.textMuted)
                        .accessibilityIdentifier("\(field.name)-duration")
                    Spacer()
                    if !entry.isRevealed {
                        Button("duration.set") { entry.reveal(); fieldInteraction() }
                            .scaledFont(15)
                            .buttonStyle(.textTarget)
                            .accessibilityIdentifier("\(field.name)-set")
                    }
                } else {
                    Text(DurationText.format(minutes: Double(entry.hours * 60 + entry.minutes)))
                        .scaledNumberFont()
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("\(field.name)-duration")
                    Spacer()
                    Button("Clear") { apply(entry.clear()) }
                        .scaledFont(15)
                        .buttonStyle(.textTarget)
                        .accessibilityIdentifier("\(field.name)-clear")
                }
            }
            if entry.isRevealed {
                HStack(spacing: 0) {
                    Picker("Hours", selection: Binding(get: { entry.hours }, set: { apply(entry.setWheels(hours: $0, minutes: entry.minutes)) })) {
                        ForEach(0...max(23, entry.hours), id: \.self) { Text(DurationText.format(hours: $0, minutes: nil)).tag($0) }
                    }
                    .accessibilityIdentifier("\(field.name)-hours")
                    Picker("Minutes", selection: Binding(get: { entry.minutes }, set: { apply(entry.setWheels(hours: entry.hours, minutes: $0)) })) {
                        ForEach(0..<60, id: \.self) { Text(DurationText.format(hours: nil, minutes: $0)).tag($0) }
                    }
                    .accessibilityIdentifier("\(field.name)-minutes")
                }
                .pickerStyle(.wheel)
                .frame(height: 110)
            }
        }
        // The collapsed tray's "Set" expands the tray; this field's wheels then show there.
        .onAppear { if durationToReveal == field.id { entry.reveal() } }
    }

    private func apply(_ change: DurationEntry.Change) {
        let new: FieldInput? = switch change {
        case .set(let minutes): .number(minutes)
        case .clear: nil
        }
        if value != new { value = new }
    }
}

extension EnvironmentValues {
    /// A duration field whose wheels should show when it appears, as if "Set" had been tapped.
    @Entry var durationToReveal: UUID? = nil
}
