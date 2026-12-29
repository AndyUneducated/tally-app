import SwiftUI
import UIKit

/// Which of a tile's two buttons a swipe shows.
enum TileSwipeSide {
    /// A swipe left: "Details", at the tile's right edge.
    case details
    /// A swipe right: "Log past", at the tile's left edge.
    case past
}

/// A tile that a swipe left gives a "Details" button and a swipe right a "Log past" button: a strip
/// in the project's color slides in over that edge of the tile. Swiped on past the middle of the
/// tile, the strip takes the whole tile (with a tap of haptics) and letting go does what its
/// button does, as a full swipe does in a list. Only a horizontal pan moves it: a vertical one
/// still scrolls the grid, a tap still reaches the tile, and touch and hold is left to reordering.
struct SwipeRevealTile<Content: View>: View {
    /// The side that is open, if any.
    let open: TileSwipeSide?
    /// The project's color, for the strips (the selected-chip style: a light fill, colored label).
    let tint: Color
    let onOpenChange: (TileSwipeSide?) -> Void
    let onDetails: () -> Void
    let onLogPast: () -> Void
    /// The project's name, for the buttons' identifiers in UI tests.
    let name: String
    @ViewBuilder let content: Content

    /// How wide a strip is when open.
    static var revealWidth: CGFloat { 76 }
    @State private var drag: CGFloat = 0
    @State private var isDragging = false
    @State private var width: CGFloat = 0
    /// Swiped far enough that letting go does what that side's button does.
    @State private var armed: TileSwipeSide?

    /// How much of a strip must show for a full swipe.
    private var fullSwipe: CGFloat { max(Self.revealWidth * 1.8, width * 0.55) }

    /// Where the tile rests: negative with the right strip out, positive with the left one.
    private var rest: CGFloat {
        switch open {
        case .details: -Self.revealWidth
        case .past: Self.revealWidth
        case nil: 0
        }
    }

    var body: some View {
        // How far the finger has pulled, from the rest: as far as the tile is wide, either way.
        let limit = max(width, Self.revealWidth)
        let pull = min(max(rest + drag, -limit), limit)
        content
            // The left strip would cover the name: the tile's content moves over with it. (The
            // right strip covers only the week's dots.)
            .offset(x: min(max(0, pull), Self.revealWidth))
            .background(Theme.tile)
            .overlay(alignment: .trailing) {
                strip(.details, shown: max(0, -pull), title: "tile.details", icon: "chart.bar",
                      id: "tile-detail-\(name)", action: onDetails)
            }
            .overlay(alignment: .leading) {
                strip(.past, shown: max(0, pull), title: "tile.past", icon: "calendar.badge.plus",
                      id: "tile-past-\(name)", action: onLogPast)
            }
            .clipShape(.rect(cornerRadius: Theme.Radius.tile))
            // The tile's border, drawn again over the strips.
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(Theme.tileBorder, lineWidth: 1))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(HorizontalPan(onChanged: { translation in
                isDragging = true
                drag = translation
                let pull = rest + translation
                let full: TileSwipeSide? = width > 0 && abs(pull) > fullSwipe ? (pull < 0 ? .details : .past) : nil
                if full != armed {
                    withAnimation(.snappy(duration: 0.2)) { armed = full }
                    UIImpactFeedbackGenerator(style: full != nil ? .medium : .light).impactOccurred()
                }
            }, onEnded: { translation, velocity, cancelled in
                // Where the finger left, not the last place it was seen moving: a quick swipe can
                // cross the full-swipe point between two reports.
                let finalPull = rest + translation
                let finished: TileSwipeSide? = width > 0 && abs(finalPull) > fullSwipe ? (finalPull < 0 ? .details : .past) : nil
                if finished != nil, armed != finished {
                    withAnimation(.snappy(duration: 0.2)) { armed = finished }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                if let side = finished, !cancelled {
                    // The strip stays over the tile while the page or sheet comes in, then goes unseen.
                    isDragging = false
                    drag = 0
                    side == .details ? onDetails() : onLogPast()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(600))
                        armed = nil
                        if open != nil { onOpenChange(nil) }
                    }
                    return
                }
                // Where a flick would carry it. A swipe opens the side it pulls out, or closes
                // the side that is open; it never goes from one side to the other.
                let landing = rest + translation + velocity * 0.15
                var next: TileSwipeSide?
                if !cancelled {
                    if landing < -Self.revealWidth / 2, open != .past { next = .details }
                    if landing > Self.revealWidth / 2, open != .details { next = .past }
                }
                withAnimation(.snappy(duration: 0.25)) {
                    drag = 0
                    isDragging = false
                    armed = nil
                    if next != open { onOpenChange(next) }
                }
            }))
            .animation(isDragging ? nil : .snappy(duration: 0.25), value: open)
    }

    /// One side's strip, `shown` points of it pulled out.
    @ViewBuilder
    private func strip(_ side: TileSwipeSide, shown: CGFloat, title: LocalizedStringKey, icon: String,
                       id: String, action: @escaping () -> Void) -> some View {
        let isFull = armed == side
        let inner: Alignment = side == .details ? .trailing : .leading
        let outer: Alignment = side == .details ? .leading : .trailing
        // Only while some of it shows: a strip waiting beyond the edge would still count in the
        // tile's accessibility frame (and so in VoiceOver's and UI tests' idea of it).
        if shown > 0 || open == side || isFull {
            Button(action: action) {
                VStack(spacing: 3) {
                    Image(systemName: icon).scaledFont(15, weight: .semibold, relativeTo: .body)
                    Text(title)
                        .scaledFont(11, weight: .semibold, relativeTo: .caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 4)
                .frame(width: Self.revealWidth)
                // The label waits at the tile's edge; on a full swipe it crosses to the other.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isFull ? outer : inner)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
            .foregroundStyle(tint)
            .frame(width: isFull ? max(width, Self.revealWidth) : max(shown, Self.revealWidth))
            .frame(maxHeight: .infinity)
            // The tint over an opaque tile, so the tile's own content never shows through.
            .background(tint.opacity(Theme.selectedFillOpacity))
            .background(Theme.tile)
            .overlay(alignment: outer) { Rectangle().fill(tint.opacity(0.35)).frame(width: 1) }
            // Slid in from beyond the tile's edge, where the tile's clip hides it.
            .offset(x: isFull ? 0 : (Self.revealWidth - min(shown, Self.revealWidth)) * (side == .details ? 1 : -1))
            .transition(.move(edge: side == .details ? .trailing : .leading))
        }
    }
}

/// A pan that starts only when the finger moves more sideways than up or down. Anything else is
/// left to the scroll view.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat, _ cancelled: Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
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
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }
    }
}
