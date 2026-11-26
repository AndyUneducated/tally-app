import EventLogCore
import SwiftData
import SwiftUI

/// The input for one field, chosen by `field.type`. `value == nil` is the "unset" state: nothing
/// is shown as chosen, and every control has a way back to it.
struct FieldControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    init(field: FieldDefinition, value: Binding<FieldInput?>) {
        self.field = field
        _value = value
    }

    var body: some View {
        switch field.type {
        case .number: NumberControl(field: field, value: $value)
        case .count: CountControl(field: field, value: $value)
        case .scale, .singleChoice: OptionsControl(field: field, value: $value, allowsMany: false)
        case .multiTag: OptionsControl(field: field, value: $value, allowsMany: true)
        case .rating: RatingControl(field: field, value: $value)
        case .boolean: BooleanControl(field: field, value: $value)
        case .duration: DurationControl(field: field, value: $value)
        case .text: TextControl(field: field, value: $value)
        }
    }
}

/// Name (with a "Required" mark) above the control in a card.
struct FieldSection: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: field.name)
                if field.isRequired {
                    Text("Required")
                        .scaledFont(10, weight: .semibold, relativeTo: .caption2)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(Capsule().stroke(Theme.textMuted, lineWidth: 1))
                }
            }
            .scaledFont(12, weight: .semibold, relativeTo: .caption)
            .foregroundStyle(Theme.textMuted)
            .padding(.leading, 4)
            FieldControl(field: field, value: $value)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.tileBorder, lineWidth: 1))
        }
    }
}

/// Number fields with edited text that is not a number; a required-fields sheet reads this to keep
/// "Done" disabled.
struct InvalidNumberFields: PreferenceKey {
    static let defaultValue: Set<UUID> = []
    static func reduce(value: inout Set<UUID>, nextValue: () -> Set<UUID>) { value.formUnion(nextValue()) }
}
