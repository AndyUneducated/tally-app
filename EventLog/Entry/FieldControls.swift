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
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(Capsule().stroke(Theme.textMuted, lineWidth: 1))
                }
            }
            .font(.system(size: 12, weight: .semibold))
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

// MARK: - Controls

private struct NumberControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?
    @State private var text: String
    @FocusState private var focused: Bool

    init(field: FieldDefinition, value: Binding<FieldInput?>) {
        self.field = field
        _value = value
        _text = State(initialValue: Self.display(value.wrappedValue, decimals: field.decimals))
    }

    var body: some View {
        HStack {
            TextField("", text: $text, prompt: Text(verbatim: field.unit ?? String(localized: "Number")))
                .keyboardType(.decimalPad)
                .font(.system(size: 17, design: .monospaced))
                .focused($focused)
                .accessibilityIdentifier("\(field.name)-number")
            if let unit = field.unit, !text.isEmpty {
                Text(verbatim: unit).foregroundStyle(Theme.textMuted)
            }
        }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: text) { _, new in
            // While typing, keep the stored value current so "Done" enables without a blur; text that
            // does not parse yet is left alone and settled by `commit` when focus leaves.
            guard focused, let number = NumberParsing.parse(new), value != .number(number) else { return }
            value = .number(number)
        }
        .onChange(of: value) { _, new in if !focused { text = Self.display(new, decimals: field.decimals) } }
        .onDisappear { commit() }
    }

    /// Empty clears the value; unparseable text snaps back to the stored value without writing.
    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if value != nil { value = nil }
            text = ""
        } else if let number = NumberParsing.parse(trimmed) {
            if value != .number(number) { value = .number(number) }
            text = Self.display(value, decimals: field.decimals)
        } else {
            text = Self.display(value, decimals: field.decimals)
        }
    }

    private static func display(_ value: FieldInput?, decimals: Int) -> String {
        guard case .number(let number)? = value else { return "" }
        return NumberParsing.format(number, decimals: decimals)
    }
}

private struct CountControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    private var count: Int? {
        if case .number(let number)? = value { Int(number) } else { nil }
    }

    var body: some View {
        HStack(spacing: 12) {
            stepper("minus", id: "minus", disabled: (count ?? 0) <= 0) { value = .number(Double((count ?? 0) - 1)) }
            Text(count.map(String.init) ?? "–")
                .font(Theme.numberFont)
                .foregroundStyle(count == nil ? Theme.textMuted : Theme.textPrimary)
                .frame(minWidth: 56)
                .accessibilityIdentifier("\(field.name)-count")
            stepper("plus", id: "plus", disabled: false) { value = .number(Double((count ?? 0) + 1)) }
            Spacer()
            if count != nil {
                Button("Clear") { value = nil }
                    .font(.system(size: 14))
                    .accessibilityIdentifier("\(field.name)-clear")
            }
        }
    }

    private func stepper(_ symbol: String, id: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .background(Theme.background, in: .circle)
                .overlay(Circle().stroke(Theme.tileBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(Text(symbol == "plus" ? "Increase" : "Decrease"))
        .accessibilityIdentifier("\(field.name)-\(id)")
    }
}

/// Scale and singleChoice (one at a time) and multiTag (many, with an inline "+").
private struct OptionsControl: View {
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
        .alert("Couldn't save", isPresented: $addFailed) { Button("OK", role: .cancel) {} }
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

private struct RatingControl: View {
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

private struct BooleanControl: View {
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

/// Hour and minute wheels; stored as minutes. 0h 0min is "unset" (the wheels cannot tell the two
/// apart), and "Clear" resets them.
private struct DurationControl: View {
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
                Text(value == nil ? "–" : Self.unitText(hours: hours, minutes: minutes))
                    .font(Theme.numberFont)
                    .foregroundStyle(value == nil ? Theme.textMuted : Theme.textPrimary)
                    .accessibilityIdentifier("\(field.name)-duration")
                Spacer()
                if value != nil {
                    Button("Clear") { hours = 0; minutes = 0; value = nil }
                        .font(.system(size: 14))
                        .accessibilityIdentifier("\(field.name)-clear")
                }
            }
            HStack(spacing: 0) {
                Picker("Hours", selection: $hours) {
                    ForEach(0...max(23, hours), id: \.self) { Text(Self.unitText(hours: $0, minutes: nil)).tag($0) }
                }
                .accessibilityIdentifier("\(field.name)-hours")
                Picker("Minutes", selection: $minutes) {
                    ForEach(0..<60, id: \.self) { Text(Self.unitText(hours: nil, minutes: $0)).tag($0) }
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

    private static func unitText(hours: Int?, minutes: Int?) -> String {
        let seconds = (hours ?? 0) * 3600 + (minutes ?? 0) * 60
        let allowed: Set<Duration.UnitsFormatStyle.Unit> = hours == nil ? [.minutes] : minutes == nil ? [.hours] : [.hours, .minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: allowed, width: .abbreviated, zeroValueUnits: .show(length: 1)))
    }
}

private struct TextControl: View {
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

// MARK: - Building blocks

private struct Chip: View {
    let label: String
    let isSelected: Bool
    var isDimmed = false
    var isDashed = false
    var isMonospaced = false
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: label)
                .font(.system(size: 15, weight: isSelected ? .semibold : .regular, design: isMonospaced ? .monospaced : .default))
                .italic(isDimmed)
                .foregroundStyle(isSelected ? Theme.onSelected : isDimmed ? Theme.textMuted : Theme.textPrimary)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
                .background(isSelected ? Theme.selected : Theme.background, in: .rect(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isSelected ? Color.clear : Theme.tileBorder,
                                      style: StrokeStyle(lineWidth: 1, dash: isDashed || isDimmed ? [4, 3] : []))
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Left-to-right, wrapping to the next row when the line is full.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (frames, CGSize(width: maxX, height: y + rowHeight))
    }
}
