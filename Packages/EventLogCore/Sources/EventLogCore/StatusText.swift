import Foundation

/// The big status of a tile or the "since last" card, split into the digits (drawn monospaced) and
/// the words (drawn in the normal proportional font).
public struct StatusText: Equatable, Sendable {
    public enum Part: Equatable, Sendable { case number(String), word(String) }
    public let parts: [Part]

    /// `daysAgoFormat` returns only the words after the number ("day ago" for 1, "days ago" otherwise).
    public init(relativeDay: RelativeDay, todayWord: String, notYetWord: String, daysAgoFormat: (Int) -> String) {
        switch relativeDay {
        case .never:
            parts = [.word(notYetWord)]
        case .today(let count):
            parts = count > 1 ? [.word(todayWord), .number("×\(count)")] : [.word(todayWord)]
        case .daysAgo(let days):
            parts = [.number("\(days)"), .word(daysAgoFormat(days))]
        }
    }

    /// One phrase for VoiceOver and tests: "3 days ago", "Today ×2".
    public var plainText: String {
        parts.map { part in
            switch part {
            case .number(let text), .word(let text): text
            }
        }
        .joined(separator: " ")
    }
}
