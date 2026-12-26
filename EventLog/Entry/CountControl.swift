import EventLogCore
import SwiftData
import SwiftUI

struct CountControl: View {
    let field: FieldDefinition
    @Binding var value: FieldInput?

    /// The stepper circle and its glyph grow with text, up to a limit.
    @ScaledMetric(relativeTo: .body) private var scaledCircle: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var scaledGlyph: CGFloat = 16
    private var circle: CGFloat { min(scaledCircle, 64) }
    private var glyph: CGFloat { min(scaledGlyph, 24) }

    private var count: Int? {
        if case .number(let number)? = value { StatisticsText.clampedInt(number) } else { nil }
    }

    var body: some View {
        HStack(spacing: 12) {
            if let count {
                stepper("minus", label: "Decrease", id: "minus", disabled: count <= 0) { value = .number(Double(count - 1)) }
                Text(String(count))
                    .scaledNumberFont()
                    .foregroundStyle(Theme.textPrimary)
                    .frame(minWidth: 56)
                    .accessibilityIdentifier("\(field.name)-count")
            } else {
                // Unset: say so in words; nothing is stored until "+" is tapped.
                Text("unset.placeholder")
                    .scaledFont(17)
                    .foregroundStyle(Theme.textMuted)
                    .accessibilityIdentifier("\(field.name)-count")
            }
            stepper("plus", label: "Increase", id: "plus", disabled: Double(count ?? 0) >= FieldValueRange.limit) { value = .number(Double((count ?? 0) + 1)) }
            Spacer(minLength: 0)
            if count != nil {
                Button("Clear") { value = nil }
                    .scaledFont(15)
                    .buttonStyle(.textTarget)
                    .accessibilityIdentifier("\(field.name)-clear")
            }
        }
    }

    private func stepper(_ symbol: String, label: LocalizedStringKey, id: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: circle, height: circle)
                .background(Theme.background, in: .circle)
                .overlay(Circle().stroke(Theme.tileBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
        .accessibilityIdentifier("\(field.name)-\(id)")
    }
}
