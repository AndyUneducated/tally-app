import EventLogCore
import SwiftData
import SwiftUI

struct NumberControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    @State private var state: NumberFieldText
    @FocusState private var focused: Bool
    private let autofocus: Bool

    init(field: FieldDefinition, value: Binding<FieldInput?>, autofocus: Bool = false) {
        self.field = field
        _value = value
        self.autofocus = autofocus
        _state = State(initialValue: NumberFieldText(stored: Self.number(value.wrappedValue), decimals: field.decimals))
    }

    var body: some View {
        HStack {
            TextField("", text: Binding(get: { state.text }, set: { apply(state.userEdited($0)) }),
                      prompt: Text("e.g. \(example)").foregroundStyle(Theme.textPlaceholder))
                .keyboardType(.decimalPad)
                .scaledFont(17, design: state.text.isEmpty ? .default : .monospaced)   // the sample text is not a number
                .focused($focused)
                .accessibilityIdentifier("\(field.name)-number")
            if let unit = field.unit, !state.text.isEmpty {
                Text(verbatim: unit).foregroundStyle(Theme.textMuted)
            }
        }
        .toolbar {
            // The decimal pad has no minus key.
            if focused {
                ToolbarItem(placement: .keyboard) {
                    Button { apply(state.toggleSign()) } label: {
                        Text(verbatim: "±").scaledFont(20, weight: .medium)
                    }
                    .accessibilityLabel(Text("Toggle sign"))
                    .accessibilityIdentifier("keyboard-sign")
                }
            }
        }
        .preference(key: InvalidNumberFields.self, value: state.hasInvalidText ? [field.id] : [])
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: value) { _, new in if !focused { state.reset(to: Self.number(new)) } }
        .onDisappear { commit() }
        .task {
            // After the sheet has finished presenting: focusing earlier brings the keyboard up
            // without its toolbar ("±" and Done).
            guard autofocus else { return }
            guard (try? await Task.sleep(for: .milliseconds(450))) != nil else { return }   // view gone
            focused = true
        }
    }

    /// "37.5 °C": a sample with the field's decimal places, then its unit. Display only.
    private var example: String {
        let sample = NumberParsing.example(decimals: field.decimals)
        guard let unit = field.unit, !unit.isEmpty else { return sample }
        return "\(sample) \(unit)"
    }

    /// Only text the user edited is ever written; see `NumberFieldText`.
    private func commit() { apply(state.commit(stored: Self.number(value))) }

    private func apply(_ change: NumberFieldText.Change) {
        switch change {
        case .set(let number): if value != .number(number) { value = .number(number) }
        case .clear: if value != nil { value = nil }
        case .none: break
        }
    }

    private static func number(_ value: FieldInput?) -> Double? {
        if case .number(let number)? = value { number } else { nil }
    }
}
