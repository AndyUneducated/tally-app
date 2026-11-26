import EventLogCore
import SwiftData
import SwiftUI

/// A choice in the field controls. Chosen: the project's identity color as a light tint, a 1 pt
/// border and the text, all in that color. Not chosen: the chip fill and a visible 1 pt border.
struct Chip: View {
    let label: String
    let isSelected: Bool
    var isDimmed = false
    var isDashed = false
    var isMonospaced = false
    var fillsWidth = false
    let action: () -> Void

    @Environment(\.projectTint) private var tint

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.chip)
        Button(action: action) {
            Text(verbatim: label)
                .scaledFont(15, weight: isSelected ? .semibold : .regular, design: isMonospaced ? .monospaced : .default)
                .italic(isDimmed)
                .foregroundStyle(isSelected ? tint : isDimmed ? Theme.textMuted : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .frame(minWidth: 44, maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
                .background(isSelected ? AnyShapeStyle(tint.opacity(Theme.selectedFillOpacity)) : AnyShapeStyle(Theme.chipFill), in: shape)
                .overlay(
                    shape.strokeBorder(isSelected ? tint : Theme.chipBorder,
                                       style: StrokeStyle(lineWidth: 1, dash: isDashed || isDimmed ? [4, 3] : []))
                )
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension EnvironmentValues {
    /// The identity color of the project whose fields are being edited; chosen chips use it.
    @Entry var projectTint: Color = Theme.textPrimary
}

/// Left-to-right, wrapping to the next row when the line is full.
struct FlowLayout: Layout {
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
