import Foundation

/// The detail tray's height: only the title row, one field, or every field.
public enum TrayMode: Equatable, Sendable { case strip, collapsed, expanded }

/// The detail tray's mode and when it closes by itself. A strip or collapsed tray closes after
/// a while without use; touching it stops that, and a value written restarts a shorter wait.
/// Once expanded it stays until closed.
public struct TrayLifecycle: Equatable, Sendable {
    /// How long an untouched tray stays.
    public static let initialTimeout: Duration = .seconds(6)
    /// How long the collapsed tray stays after a value is written in it.
    public static let afterValueTimeout: Duration = .seconds(4)

    public private(set) var mode: TrayMode
    /// When to close if nothing else happens; nil means never. The view restarts its timer each
    /// time this changes or a value is written.
    public private(set) var autoDismissAfter: Duration?

    public init(plan: TrayPlan) {
        mode = plan.isStrip ? .strip : .collapsed
        autoDismissAfter = Self.initialTimeout
    }

    /// Any touch that is not a written value (a drag, focusing a text box, revealing a control):
    /// the tray stays until a value is written or it is closed.
    public mutating func touched() {
        autoDismissAfter = nil
    }

    /// A value was written in the collapsed tray: it stays a little longer, counted afresh from
    /// each write. No effect once expanded.
    public mutating func valueCommitted() {
        guard mode != .expanded else { return }
        autoDismissAfter = Self.afterValueTimeout
    }

    /// Shows every field; the tray then never closes by itself.
    public mutating func expand() {
        mode = .expanded
        autoDismissAfter = nil
    }
}
