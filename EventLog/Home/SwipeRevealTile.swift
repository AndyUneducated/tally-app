import SwiftUI
import UIKit

/// A tile that a swipe left gives "History" and "Edit" buttons: a strip in the project's color slides in over
/// the tile's right edge, so the name stays in view. Only a horizontal pan moves it: a vertical
/// one still scrolls the grid, a tap still reaches the tile, and a long press is left to the
/// tile's drag and drop.
struct SwipeRevealTile<Content: View>: View {
    let isOpen: Bool
    /// The project's color, for the strip (the selected-chip style: a light fill, colored label).
    let tint: Color
    let onOpenChange: (Bool) -> Void
    let onHistory: () -> Void
    let onEdit: () -> Void
    /// The project's name, for the buttons' identifiers in UI tests.
    let name: String
    @ViewBuilder let content: Content

    /// How wide the strip is when open.
    static var revealWidth: CGFloat { 76 }
    @State private var drag: CGFloat = 0
    @State private var isDragging = false

    var body: some View {
        let rest: CGFloat = isOpen ? Self.revealWidth : 0
        // How much of the strip shows; past its width the finger pulls it at a third of the speed.
        let raw = rest - drag
        let shown = raw > Self.revealWidth ? Self.revealWidth + (raw - Self.revealWidth) / 3 : max(0, raw)
        content
            .overlay(alignment: .trailing) {
                // Only while some of it shows: a strip waiting beyond the edge would still count
                // in the tile's accessibility frame (and so in VoiceOver's and UI tests' idea of it).
                if shown > 0 || isOpen {
                VStack(spacing: 0) {
                    action("History", icon: "chart.bar", id: "tile-history-\(name)", run: onHistory)
                    Rectangle().fill(tint.opacity(0.35)).frame(height: 1)
                    action("Edit", icon: "pencil", id: "tile-edit-\(name)", run: onEdit)
                }
                .foregroundStyle(tint)
                .frame(width: max(shown, Self.revealWidth))
                .frame(maxHeight: .infinity)
                // The tint over an opaque tile, so the tile's own content never shows through.
                .background(tint.opacity(Theme.selectedFillOpacity))
                .background(Theme.tile)
                .overlay(alignment: .leading) { Rectangle().fill(tint.opacity(0.35)).frame(width: 1) }
                // Slid in from beyond the tile's right edge, where the tile's clip hides it.
                .offset(x: Self.revealWidth - min(shown, Self.revealWidth))
                .transition(.move(edge: .trailing))
                }
            }
            .clipShape(.rect(cornerRadius: Theme.Radius.tile))
            // The tile's border, drawn again over the strip.
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(Theme.tileBorder, lineWidth: 1))
            .gesture(HorizontalPan(isOpen: isOpen, onChanged: { translation in
                isDragging = true
                drag = translation
            }, onEnded: { translation, velocity in
                let landing = rest - translation
                let open = velocity < -300 || (velocity <= 300 && landing > Self.revealWidth / 2)
                withAnimation(.snappy(duration: 0.25)) {
                    drag = 0
                    isDragging = false
                    if open != isOpen { onOpenChange(open) }
                }
            }))
            .animation(isDragging ? nil : .snappy(duration: 0.25), value: isOpen)
    }

    /// Half of the strip: about 42 points high at the default size, more with larger text.
    private func action(_ title: LocalizedStringKey, icon: String, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 2) {
                Image(systemName: icon).scaledFont(14, weight: .semibold, relativeTo: .body)
                Text(title)
                    .scaledFont(11, weight: .semibold, relativeTo: .caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// A pan that starts only when the finger moves more sideways than up or down: leftwards on a
/// closed tile, either way on an open one. Anything else is left to the scroll view.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .changed:
            onChanged(translation)
        case .ended, .cancelled, .failed:
            onEnded(translation, recognizer.velocity(in: recognizer.view).x)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
            return velocity.x < 0 || isOpen
        }
    }
}
