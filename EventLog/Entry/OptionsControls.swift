import EventLogCore
import SwiftData
import SwiftUI

/// Scale and singleChoice (one at a time) and multiTag (many, with an inline "+").
struct OptionsControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    let allowsMany: Bool
    @State private var isAdding = false
    @State private var newLabel = ""
    @State private var addFailed = false

    private var selected: [UUID] {
        if case .options(let ids)? = value { ids } else { [] }
    }

    /// Live options in order, plus removed ones this entry still carries (shown dimmed).
    private var options: [FieldOption] {
        field.options.filter { !$0.isRemoved || selected.contains($0.id) }
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options) { option in
                Chip(label: option.label, isSelected: selected.contains(option.id), isDimmed: option.isRemoved) {
                    toggle(option.id)
                }
                .accessibilityIdentifier("\(field.name)-\(option.label)")
            }
            if allowsMany {
                Chip(label: "＋", isSelected: false, isDashed: true) { newLabel = ""; isAdding = true }
                    .accessibilityLabel(Text("Add option"))
                    .accessibilityIdentifier("\(field.name)-add")
            }
        }
        .alert("New option", isPresented: $isAdding) {
            TextField("Name", text: $newLabel)
            Button("Add", action: add)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't save", isPresented: $addFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
    }

    private func toggle(_ id: UUID) {
        let current = selected
        if current.contains(id) {
            let rest = current.filter { $0 != id }
            value = rest.isEmpty ? nil : .options(rest)
        } else {
            value = .options(allowsMany ? current + [id] : [id])
        }
    }

    private func add() {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let context = field.modelContext,
              let option = try? ProjectService(context: context).addOption(to: field, label: trimmed)
        else { addFailed = true; return }
        if !selected.contains(option.id) { value = .options(selected + [option.id]) }
    }
}

struct RatingControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    private var rating: Int? {
        if case .number(let number)? = value { Int(number) } else { nil }
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(1...max(1, field.ratingMax), id: \.self) { level in
                Chip(label: "\(level)", isSelected: rating == level, isMonospaced: true) {
                    value = rating == level ? nil : .number(Double(level))
                }
                .accessibilityIdentifier("\(field.name)-\(level)")
            }
        }
    }
}

struct BooleanControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    var body: some View {
        HStack(spacing: 8) {
            choice(String(localized: "Yes"), is: true)
            choice(String(localized: "No"), is: false)
        }
    }

    private func choice(_ label: String, is answer: Bool) -> some View {
        Chip(label: label, isSelected: value == .bool(answer), fillsWidth: true) {
            value = value == .bool(answer) ? nil : .bool(answer)
        }
        .accessibilityIdentifier("\(field.name)-\(answer ? "yes" : "no")")
    }
}
