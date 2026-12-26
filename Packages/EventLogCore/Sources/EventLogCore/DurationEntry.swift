import Foundation

/// The state behind a duration control: whether its hour and minute wheels are showing, and what
/// they read. An unset duration is collapsed (no wheels); revealing them writes nothing. A value is
/// written only when the wheels leave 0h 0m.
public struct DurationEntry: Equatable, Sendable {
    /// What the control should do to the stored value.
    public enum Change: Equatable, Sendable {
        case set(Double)   // minutes
        case clear
    }

    public private(set) var isRevealed: Bool
    public private(set) var hours: Int
    public private(set) var minutes: Int

    /// `stored` is the entry's duration in minutes, nil when the field was never filled.
    public init(stored: Double?) {
        if let stored {
            // Clamped first: `Int(_:)` traps on a huge or non-finite value (an old build could store one).
            let safe = stored.isFinite ? min(max(stored, 0), FieldValueRange.maxDurationMinutes) : 0
            let total = Int(safe.rounded())
            hours = total / 60
            minutes = total % 60
            isRevealed = true
        } else {
            hours = 0
            minutes = 0
            isRevealed = false
        }
    }

    /// "Set": shows the wheels at what they read. Nothing is written.
    public mutating func reveal() {
        isRevealed = true
    }

    /// The wheels moved. 0h 0m is "unset" (the wheels cannot tell the two apart) and stays revealed
    /// so the user can keep adjusting.
    public mutating func setWheels(hours: Int, minutes: Int) -> Change {
        self.hours = hours
        self.minutes = minutes
        let total = hours * 60 + minutes
        return total == 0 ? .clear : .set(Double(total))
    }

    /// "Clear": back to unset, wheels hidden.
    public mutating func clear() -> Change {
        hours = 0
        minutes = 0
        isRevealed = false
        return .clear
    }
}
