import CoreGraphics
import Foundation
import Testing
@testable import EventLog

/// The home grid's touch and hold reordering, without a screen: a 2-column grid of 100×80 tiles,
/// 10 apart, whose origin is at (20, 200) on a 400×800 screen.
@MainActor
struct TileReorderTests {
    private let ids = (0..<6).map { _ in UUID() }

    private func slot(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index % 2) * 110, y: CGFloat(index / 2) * 90, width: 100, height: 80)
    }

    /// The middle of a slot, on screen.
    private func screen(_ index: Int) -> CGPoint {
        CGPoint(x: slot(index).midX + 20, y: slot(index).midY + 200)
    }

    private func make(committed: @escaping ([UUID]) -> Void = { _ in }) -> TileReorder {
        let reorder = TileReorder()
        for (index, id) in ids.enumerated() { reorder.frames[id] = slot(index) }
        reorder.gridOrigin = CGPoint(x: 20, y: 200)
        reorder.viewport = CGRect(x: 0, y: 0, width: 400, height: 800)
        reorder.commit = committed
        return reorder
    }

    @Test func aHeldTileFloatsWhereItWasAndFollowsTheFinger() {
        let reorder = make()
        let finger = CGPoint(x: screen(0).x + 12, y: screen(0).y - 7)
        reorder.begin(ids[0], in: ids, finger: finger)
        #expect(reorder.dragging == ids[0])
        #expect(reorder.isActive)
        #expect(reorder.lifted)
        #expect(reorder.order == ids)
        #expect(reorder.floating == slot(0).offsetBy(dx: 20, dy: 200), "no jump under the finger")
        reorder.move(finger: CGPoint(x: finger.x + 5, y: finger.y + 9))
        #expect(reorder.floating == slot(0).offsetBy(dx: 25, dy: 209))
        #expect(reorder.order == ids, "still over its own place")
    }

    @Test func theTileUnderTheHeldOneGivesUpItsPlaceAtOnce() {
        let reorder = make()
        reorder.begin(ids[0], in: ids, finger: screen(0))
        reorder.move(finger: screen(3))
        #expect(reorder.order == [ids[1], ids[2], ids[3], ids[0], ids[4], ids[5]])
        // The places are known before the grid lays out again: staying there changes nothing more.
        #expect(reorder.frames[ids[0]] == slot(3))
        #expect(reorder.frames[ids[3]] == slot(2))
        reorder.move(finger: CGPoint(x: screen(3).x + 2, y: screen(3).y + 2))
        #expect(reorder.order == [ids[1], ids[2], ids[3], ids[0], ids[4], ids[5]])
        // Back to the start: the first order again.
        reorder.move(finger: screen(0))
        #expect(reorder.order == ids)
    }

    @Test func betweenTilesAndOutsideTheGridNothingMoves() {
        let reorder = make()
        reorder.begin(ids[2], in: ids, finger: screen(2))
        reorder.move(finger: CGPoint(x: 20 + 105, y: screen(2).y))      // the gap between columns
        #expect(reorder.order == ids)
        reorder.move(finger: CGPoint(x: screen(5).x, y: 200 + 400))     // under the last row
        #expect(reorder.order == ids)
    }

    @Test func lettingGoSavesTheOrderOnceAndSettlesIntoThePlace() async throws {
        var saved: [[UUID]] = []
        let reorder = make { saved.append($0) }
        reorder.begin(ids[5], in: ids, finger: screen(5))
        reorder.move(finger: screen(0))
        reorder.end()
        let expected = [ids[5]] + ids.dropLast()
        #expect(saved == [expected])
        #expect(reorder.floating == slot(0).offsetBy(dx: 20, dy: 200), "the copy lands on its place")
        #expect(!reorder.lifted)
        #expect(reorder.isActive, "still settling: a tap must not log yet")
        // A second end (the recognizer's cancel after its end) and a move change nothing.
        reorder.end()
        reorder.move(finger: screen(3))
        #expect(saved.count == 1)
        try await Task.sleep(for: .seconds(TileReorder.settleDuration + 0.3))
        #expect(!reorder.isActive)
        #expect(reorder.dragging == nil)
    }

    @Test func aTileWithoutAKnownPlaceOrNotInTheGridIsNotLifted() {
        let reorder = make()
        reorder.begin(UUID(), in: ids, finger: screen(0))
        #expect(!reorder.isActive)
        reorder.frames[ids[1]] = nil
        reorder.begin(ids[1], in: ids, finger: screen(1))
        #expect(!reorder.isActive)
        // One tile at a time.
        reorder.begin(ids[0], in: ids, finger: screen(0))
        reorder.begin(ids[2], in: ids, finger: screen(2))
        #expect(reorder.dragging == ids[0])
    }

    @Test func nearTheBottomEdgeTheGridScrollsUnderTheHeldTile() async throws {
        let reorder = make()
        var scrolled: [CGFloat] = []
        reorder.scrollTo = { scrolled.append($0) }
        reorder.scrollY = 0
        reorder.maxScrollY = 300
        reorder.begin(ids[0], in: ids, finger: screen(0))
        reorder.move(finger: CGPoint(x: screen(0).x, y: 790))
        try await Task.sleep(for: .milliseconds(400))
        let far = try #require(scrolled.last)
        #expect(far > 20, "scrolled \(scrolled.count) times, to \(far)")
        #expect(scrolled == scrolled.sorted(), "only downwards")
        #expect(reorder.gridOrigin.y == 200 - far, "the grid moved up under the finger")
        // Away from the edge it stops; at the top it scrolls back, never past the start.
        reorder.move(finger: CGPoint(x: screen(0).x, y: 400))
        try await Task.sleep(for: .milliseconds(100))
        let count = scrolled.count
        try await Task.sleep(for: .milliseconds(200))
        #expect(scrolled.count == count)
        reorder.move(finger: CGPoint(x: screen(0).x, y: 5))
        try await Task.sleep(for: .seconds(1.2))
        #expect(scrolled.last == 0)
        reorder.end()
    }
}
