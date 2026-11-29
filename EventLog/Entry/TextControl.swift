import EventLogCore
import SwiftData
import SwiftUI

struct TextControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    /// Fixed height (scrolling inside itself) instead of growing with its lines; see
    /// `EnvironmentValues.fixedHeightTextBox`.
    @Environment(\.fixedHeightTextBox) private var fixedHeight
    @State private var text: String
    @FocusState private var focused: Bool
    private let autofocus: Bool

    init(field: FieldDefinition, value: Binding<FieldInput?>, autofocus: Bool = false) {
        self.field = field
        _value = value
        self.autofocus = autofocus
        if case .text(let string)? = value.wrappedValue { _text = State(initialValue: string) } else { _text = State(initialValue: "") }
    }

    var body: some View {
        TextEditor(text: $text)
            .focused($focused)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 80, maxHeight: fixedHeight ? 80 : .infinity)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Optional")
                        .foregroundStyle(Theme.textPlaceholder)
                        .padding(.top, 8).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier("\(field.name)-text")
            .task {
                // After the sheet has finished presenting: focusing earlier brings the keyboard up
                // without its toolbar ("±" and Done).
                guard autofocus else { return }
                guard (try? await Task.sleep(for: .milliseconds(450))) != nil else { return }   // view gone
                focused = true
            }
            .onChange(of: text) { _, new in
                // Blank text is "unset": the service drops it, and so does the binding.
                let next: FieldInput? = new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .text(new)
                if value != next { value = next }
            }
    }
}

extension EnvironmentValues {
    /// The collapsed detail tray holds still while the keyboard is up, so its text box must not
    /// grow with its lines.
    @Entry var fixedHeightTextBox = false
}
