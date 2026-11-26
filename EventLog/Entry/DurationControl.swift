import EventLogCore
import SwiftData
import SwiftUI

/// Hour and minute wheels; stored as minutes. 0h 0min is "unset" (the wheels cannot tell the two
/// apart), and "Clear" resets them.
struct DurationControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    @State private var hours: Int
    @State private var minutes: Int

    init(field: FieldDefinition, value: Binding<FieldInput?>) {
        self.field = field
        _value = value
        var total = 0
        if case .number(let number)? = value.wrappedValue { total = max(0, Int(number)) }
        _hours = State(initialValue: total / 60)
        _minutes = State(initialValue: total % 60)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if value == nil {
                    // Unset: say so in words; "Set" starts from half an hour. Nothing is stored before.
                    Text("unset.placeholder")
                        .scaledFont(17)
                        .foregroundStyle(Theme.textMuted)
                        .accessibilityIdentifier("\(field.name)-duration")
                    Spacer()
                    Button("duration.set") { hours = 0; minutes = 30 }
                        .scaledFont(15)
                        .accessibilityIdentifier("\(field.name)-set")
                } else {
                    Text(DurationText.format(minutes: Double(hours * 60 + minutes)))
                        .scaledNumberFont()
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("\(field.name)-duration")
                    Spacer()
                    Button("Clear") { hours = 0; minutes = 0; value = nil }
                        .scaledFont(15)
                        .accessibilityIdentifier("\(field.name)-clear")
                }
            }
            HStack(spacing: 0) {
                Picker("Hours", selection: $hours) {
                    ForEach(0...max(23, hours), id: \.self) { Text(DurationText.format(hours: $0, minutes: nil)).tag($0) }
                }
                .accessibilityIdentifier("\(field.name)-hours")
                Picker("Minutes", selection: $minutes) {
                    ForEach(0..<60, id: \.self) { Text(DurationText.format(hours: nil, minutes: $0)).tag($0) }
                }
                .accessibilityIdentifier("\(field.name)-minutes")
            }
            .pickerStyle(.wheel)
            .frame(height: 110)
        }
        .onChange(of: hours) { _, _ in sync() }
        .onChange(of: minutes) { _, _ in sync() }
    }

    private func sync() {
        let total = hours * 60 + minutes
        let new: FieldInput? = total == 0 ? nil : .number(Double(total))
        if value != new { value = new }
    }
}
