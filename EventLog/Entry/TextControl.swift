import EventLogCore
import SwiftData
import SwiftUI

struct TextControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    @State private var text: String

    init(field: FieldDefinition, value: Binding<FieldInput?>) {
        self.field = field
        _value = value
        if case .text(let string)? = value.wrappedValue { _text = State(initialValue: string) } else { _text = State(initialValue: "") }
    }

    var body: some View {
        TextEditor(text: $text)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 80)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Optional")
                        .foregroundStyle(Theme.textMuted)
                        .padding(.top, 8).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier("\(field.name)-text")
            .onChange(of: text) { _, new in
                // Blank text is "unset": the service drops it, and so does the binding.
                let next: FieldInput? = new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .text(new)
                if value != next { value = next }
            }
    }
}
