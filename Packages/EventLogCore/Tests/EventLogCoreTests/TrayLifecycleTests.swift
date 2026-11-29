import Foundation
import Testing
@testable import EventLogCore

// The detail tray's mode and auto-dismiss timer (design rules 1 and 3).

private let withFields = TrayPlan(activeFields: [.init(id: UUID(), isRequired: false), .init(id: UUID(), isRequired: false)])

@Test func startsCollapsedWithSixSeconds() {
    let collapsed = TrayLifecycle(plan: withFields)
    #expect(collapsed.mode == .collapsed)
    #expect(collapsed.autoDismissAfter == .seconds(6))
    let strip = TrayLifecycle(plan: TrayPlan(activeFields: []))
    #expect(strip.mode == .strip)
    #expect(strip.autoDismissAfter == .seconds(6))
    #expect(TrayLifecycle.initialTimeout == .seconds(6))
    #expect(TrayLifecycle.afterValueTimeout == .seconds(4))
}

@Test func touchStopsTheTimer() {
    var life = TrayLifecycle(plan: withFields)
    life.touched()
    #expect(life.autoDismissAfter == nil)
    #expect(life.mode == .collapsed)
    life.valueCommitted()
    #expect(life.autoDismissAfter == .seconds(4))
}

@Test func valueRestartsFourSeconds() {
    var life = TrayLifecycle(plan: withFields)
    life.valueCommitted()
    #expect(life.autoDismissAfter == .seconds(4))
    life.valueCommitted()
    #expect(life.autoDismissAfter == .seconds(4))
    #expect(life.mode == .collapsed)
}

@Test func expandIsStickyAndNeverTimesOut() {
    var life = TrayLifecycle(plan: withFields)
    life.expand()
    #expect(life.mode == .expanded)
    #expect(life.autoDismissAfter == nil)
    life.valueCommitted()
    #expect(life.autoDismissAfter == nil)
    life.touched()
    #expect(life.autoDismissAfter == nil)
    #expect(life.mode == .expanded)
}
