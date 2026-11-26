import EventLogCore
import SwiftData
import SwiftUI

/// The input for one field, chosen by `field.type`. `value == nil` is the "unset" state: nothing
/// is shown as chosen, and every control has a way back to it.
struct FieldControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    var autofocus = false

    init(field: FieldDefinition, value: Binding<FieldInput?>, autofocus: Bool = false) {
        self.field = field
        _value = value
        self.autofocus = autofocus
    }

    var body: some View {
        switch field.type {
        case .number: NumberControl(field: field, value: $value, autofocus: autofocus)
        case .count: CountControl(field: field, value: $value)
        case .scale, .singleChoice: OptionsControl(field: field, value: $value, allowsMany: false)
        case .multiTag: OptionsControl(field: field, value: $value, allowsMany: true)
        case .rating: RatingControl(field: field, value: $value)
        case .boolean: BooleanControl(field: field, value: $value)
        case .duration: DurationControl(field: field, value: $value)
        case .text: TextControl(field: field, value: $value, autofocus: autofocus)
        }
    }
}

/// Name (with a "Required" mark) above the control in a card.
struct FieldSection: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    /// Put the keyboard up for this field when it appears (number and text only).
    var autofocus = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: field.name)
                    .scaledFont(12, weight: .semibold, relativeTo: .caption)
                if field.isRequired {
                    // Plain muted words, not a badge.
                    Text("Required")
                        .scaledFont(12, relativeTo: .caption)
                }
            }
            .foregroundStyle(Theme.textMuted)
            .padding(.leading, 4)
            FieldControl(field: field, value: $value, autofocus: autofocus)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
        }
    }
}

/// Number fields with edited text that is not a number; a required-fields sheet reads this to keep
/// "Done" disabled.
struct InvalidNumberFields: PreferenceKey {
    static let defaultValue: Set<UUID> = []
    static func reduce(value: inout Set<UUID>, nextValue: () -> Set<UUID>) { value.formUnion(nextValue()) }
}
