import EventLogCore
import SwiftData
import SwiftUI

struct Chip: View {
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
                .scaledFont(15, weight: isSelected ? .semibold : .regular, design: isMonospaced ? .monospaced : .default)
                .italic(isDimmed)
                .foregroundStyle(isSelected ? Theme.onSelected : isDimmed ? Theme.textMuted : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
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
