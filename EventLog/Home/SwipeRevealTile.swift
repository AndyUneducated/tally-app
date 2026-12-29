import SwiftUI
import UIKit

/// A tile that a swipe left gives a "Details" button: a strip in the project's color slides in over
/// the tile's right edge, so the name stays in view. Swiped on past the middle of the tile, the
/// strip takes the whole tile (with a tap of haptics) and letting go opens the details at once,
/// as a full swipe does in a list. Only a horizontal pan moves it: a vertical one still scrolls
/// the grid, a tap still reaches the tile, and touch and hold is left to reordering.
struct SwipeRevealTile<Content: View>: View {
    let isOpen: Bool
    /// The project's color, for the strip (the selected-chip style: a light fill, colored label).
    let tint: Color
    let onOpenChange: (Bool) -> Void
    let onDetails: () -> Void
    /// The project's name, for the button's identifier in UI tests.
    let name: String
    @ViewBuilder let content: Content

    /// How wide the strip is when open.
    static var revealWidth: CGFloat { 76 }
    @State private var drag: CGFloat = 0
    @State private var isDragging = false
    @State private var width: CGFloat = 0
    /// Swiped far enough that letting go opens the details.
    @State private var armed = false

    /// How much of the strip must show for a full swipe.
    private var fullSwipe: CGFloat { max(Self.revealWidth * 1.8, width * 0.55) }

    var body: some View {
        let rest: CGFloat = isOpen ? Self.revealWidth : 0
        // How much of the strip shows: it follows the finger, as far as the tile is wide.
        let shown = max(0, min(rest - drag, max(width, Self.revealWidth)))
        content
            .overlay(alignment: .trailing) {
                // Only while some of it shows: a strip waiting beyond the edge would still count
                // in the tile's accessibility frame (and so in VoiceOver's and UI tests' idea of it).
                if shown > 0 || isOpen || armed {
                Button(action: onDetails) {
                    VStack(spacing: 3) {
                        Image(systemName: "chart.bar").scaledFont(15, weight: .semibold, relativeTo: .body)
                        Text("tile.details")
                            .scaledFont(11, weight: .semibold, relativeTo: .caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 4)
                    .frame(width: Self.revealWidth)
                    // The label waits at the right; on a full swipe it crosses to the left edge.
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: armed ? .leading : .trailing)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tile-detail-\(name)")
                .foregroundStyle(tint)
                .frame(width: armed ? max(width, Self.revealWidth) : max(shown, Self.revealWidth))
                .frame(maxHeight: .infinity)
                // The tint over an opaque tile, so the tile's own content never shows through.
                .background(tint.opacity(Theme.selectedFillOpacity))
                .background(Theme.tile)
                .overlay(alignment: .leading) { Rectangle().fill(tint.opacity(0.35)).frame(width: 1) }
                // Slid in from beyond the tile's right edge, where the tile's clip hides it.
                .offset(x: armed ? 0 : Self.revealWidth - min(shown, Self.revealWidth))
                .transition(.move(edge: .trailing))
                }
            }
            .clipShape(.rect(cornerRadius: Theme.Radius.tile))
            // The tile's border, drawn again over the strip.
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(Theme.tileBorder, lineWidth: 1))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(HorizontalPan(isOpen: isOpen, onChanged: { translation in
                isDragging = true
                drag = translation
                let full = width > 0 && rest - translation > fullSwipe
                if full != armed {
                    withAnimation(.snappy(duration: 0.2)) { armed = full }
                    UIImpactFeedbackGenerator(style: full ? .medium : .light).impactOccurred()
                }
            }, onEnded: { translation, velocity, cancelled in
                if armed && !cancelled {
                    // The strip stays over the tile while the page comes in, then goes unseen.
                    isDragging = false
                    drag = 0
                    onDetails()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(600))
                        armed = false
                        if isOpen { onOpenChange(false) }
                    }
                    return
                }
                let landing = rest - translation
                let open = !cancelled && (velocity < -300 || (velocity <= 300 && landing > Self.revealWidth / 2))
                withAnimation(.snappy(duration: 0.25)) {
                    drag = 0
                    isDragging = false
                    armed = false
                    if open != isOpen { onOpenChange(open) }
                }
            }))
            .animation(isDragging ? nil : .snappy(duration: 0.25), value: isOpen)
    }
}

/// A pan that starts only when the finger moves more sideways than up or down: leftwards on a
/// closed tile, either way on an open one. Anything else is left to the scroll view.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat, _ cancelled: Bool) -> Void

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
            onEnded(translation, recognizer.velocity(in: recognizer.view).x, recognizer.state != .ended)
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
