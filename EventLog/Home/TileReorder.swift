import SwiftUI
import UIKit

/// Touch and hold reordering of the home grid, in the manner of the iOS Home Screen: the tile
/// lifts with a tap of haptics, follows the finger, and the tiles it passes over move out of its
/// way at once (a tick each time). It settles into its new place when let go. Near the top or
/// bottom of the screen the grid scrolls under it.
///
/// The grid shows `order` while a tile is held; the new order is saved once, on the drop.
@Observable @MainActor
final class TileReorder {
    /// The tile in the hand (or settling into its place), which the grid hides: a copy floats over it.
    private(set) var dragging: UUID?
    /// The grid's order while a tile is held.
    private(set) var order: [UUID] = []
    /// Raised: larger, with a shadow.
    private(set) var lifted = false
    /// Where the floating copy is, in global coordinates.
    private(set) var floating: CGRect = .zero

    /// Each visible tile's frame in the grid's coordinate space, kept up to date by the grid.
    @ObservationIgnored var frames: [UUID: CGRect] = [:]
    /// The grid's origin and the scroll view's frame, in global coordinates.
    @ObservationIgnored var gridOrigin: CGPoint = .zero
    @ObservationIgnored var viewport: CGRect = .zero
    /// How far the grid is scrolled, how far it can be, and a way to scroll it.
    @ObservationIgnored var scrollY: CGFloat = 0
    @ObservationIgnored var maxScrollY: CGFloat = 0
    @ObservationIgnored var scrollTo: (CGFloat) -> Void = { _ in }
    /// Saves the new order.
    @ObservationIgnored var commit: ([UUID]) -> Void = { _ in }

    @ObservationIgnored private var finger: CGPoint = .zero
    /// From the tile's corner to the finger, so the tile does not jump under it.
    @ObservationIgnored private var grab: CGSize = .zero
    @ObservationIgnored private var settling = false
    @ObservationIgnored private var autoscroll: Task<Void, Never>?
    @ObservationIgnored private let liftHaptic = UIImpactFeedbackGenerator(style: .medium)
    @ObservationIgnored private let moveHaptic = UISelectionFeedbackGenerator()
    @ObservationIgnored private let dropHaptic = UIImpactFeedbackGenerator(style: .soft)

    /// How long the tile takes to settle after the drop.
    static let settleDuration: TimeInterval = 0.28
    /// The band at the top and bottom of the scroll view where a held tile scrolls the grid.
    static let scrollZone: CGFloat = 80

    /// A held tile: true while one is in the hand or settling, when a tap must not log.
    var isActive: Bool { dragging != nil }

    func begin(_ id: UUID, in current: [UUID], finger: CGPoint) {
        guard dragging == nil, let frame = frames[id], current.contains(id) else { return }
        let origin = CGPoint(x: frame.minX + gridOrigin.x, y: frame.minY + gridOrigin.y)
        order = current
        self.finger = finger
        grab = CGSize(width: finger.x - origin.x, height: finger.y - origin.y)
        floating = CGRect(origin: origin, size: frame.size)
        settling = false
        dragging = id
        liftHaptic.impactOccurred()
        moveHaptic.prepare()
        withAnimation(.snappy(duration: 0.2)) { lifted = true }
        startAutoscroll()
    }

    func move(finger: CGPoint) {
        guard dragging != nil, !settling else { return }
        self.finger = finger
        floating.origin = CGPoint(x: finger.x - grab.width, y: finger.y - grab.height)
        retarget()
    }

    func end() {
        guard let id = dragging, !settling else { return }
        settling = true
        autoscroll?.cancel()
        autoscroll = nil
        commit(order)
        dropHaptic.impactOccurred()
        let rest = frames[id].map { $0.offsetBy(dx: gridOrigin.x, dy: gridOrigin.y) } ?? floating
        withAnimation(.snappy(duration: Self.settleDuration)) {
            floating = rest
            lifted = false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.settleDuration))
            dragging = nil
            settling = false
            order = []
        }
    }

    /// The tile under the middle of the held one gives up its place, and those between close up.
    private func retarget() {
        guard let id = dragging, let from = order.firstIndex(of: id) else { return }
        let center = CGPoint(x: floating.midX - gridOrigin.x, y: floating.midY - gridOrigin.y)
        guard let target = order.first(where: { $0 != id && frames[$0]?.contains(center) == true }),
              let to = order.firstIndex(of: target) else { return }
        let slots = order.map { frames[$0] }
        withAnimation(.snappy(duration: 0.3)) { order.insert(order.remove(at: from), at: to) }
        // The places as they will be laid out, at once: the grid reports them only after its
        // next layout, and until then the same tile would still be found under the finger.
        for (index, moved) in order.enumerated() {
            if let slot = slots[index] { frames[moved] = slot }
        }
        moveHaptic.selectionChanged()
        moveHaptic.prepare()
    }

    private func startAutoscroll() {
        autoscroll?.cancel()
        autoscroll = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                self?.autoscrollStep()
            }
        }
    }

    /// Faster the nearer the finger is to the edge, up to 14 points a frame.
    private func autoscrollStep() {
        guard dragging != nil, !settling, viewport.height > Self.scrollZone * 3 else { return }
        let zone = Self.scrollZone
        var delta: CGFloat = 0
        if finger.y < viewport.minY + zone {
            delta = -14 * min(1, (viewport.minY + zone - finger.y) / zone)
        } else if finger.y > viewport.maxY - zone {
            delta = 14 * min(1, (finger.y - (viewport.maxY - zone)) / zone)
        }
        let target = min(max(scrollY + delta, 0), max(maxScrollY, 0))
        guard abs(target - scrollY) > 0.5 else { return }
        gridOrigin.y -= target - scrollY
        scrollY = target
        scrollTo(target)
        retarget()
    }
}

/// Touch and hold, then drag: starts after a still press, so a scroll or a swipe that begins at
/// once is left alone, and once it has started the scroll view no longer follows the finger.
struct HoldToDrag: UIGestureRecognizerRepresentable {
    /// The finger, in global coordinates.
    let onBegan: (CGPoint) -> Void
    let onMoved: (CGPoint) -> Void
    let onEnded: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.35
        return press
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let finger = context.converter.location(in: .global)
        switch recognizer.state {
        case .began: onBegan(finger)
        case .changed: onMoved(finger)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }
}
