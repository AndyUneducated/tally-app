import Foundation

/// A project as the related-projects analysis reads it: plain values, copied on the main actor.
public struct RelatedInput: Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Any order, repeats allowed.
    public var days: [LocalDay]

    public init(id: UUID, name: String, days: [LocalDay]) {
        self.id = id
        self.name = name
        self.days = days
    }
}

/// "After A, B within N days" against how often B shows up in any N days.
public struct RelatedPair: Equatable, Sendable, Identifiable {
    public var fromID: UUID
    public var fromName: String
    public var toID: UUID
    public var toName: String
    public var window: Int
    /// The first day of the shared history (the later of the two first days).
    public var start: LocalDay
    /// Days of A that start a complete window inside the shared history.
    public var anchors: Int
    /// Of those, how many had B within the N days after (the co-occurrences).
    public var hits: Int
    /// Every day of the shared history that starts a complete window.
    public var windows: Int
    /// Of those, how many windows hold a day of B.
    public var windowsWithTarget: Int

    public var id: String { "\(fromID)-\(toID)-\(window)" }
    /// P(B within N days after A) = hits / anchors.
    public var conditional: Double { Double(hits) / Double(anchors) }
    /// P(B in a random N-day window) = windowsWithTarget / windows.
    public var baseline: Double { Double(windowsWithTarget) / Double(windows) }
    /// conditional / baseline; above 1 means B follows A more often than usual.
    public var lift: Double { conditional / baseline }
}

public struct RelatedAnalysis: Equatable, Sendable {
    /// At most `RelatedProjects.limit`, highest lift first.
    public var pairs: [RelatedPair]
    /// Projects with fewer than `RelatedProjects.minimumDays` distinct days, in input order.
    public var notEnoughData: [UUID]
}

/// Cross-project correlation (spec 7.2). Pure; run it off the main actor.
///
/// Definitions, all on calendar days (`LocalDay`), for a pair A -> B and a window of N days:
/// - Shared history: from the later of the two projects' first days through `today`. Days before
///   it are ignored (the other project was not being tracked yet), and so are days after `today`.
/// - A window starting on day t is the N days t+1 ... t+N: strictly after t, because entries carry
///   no reliable order within a day, so B on the same day as A never counts as "after".
///   Only complete windows count: t+N must not pass `today`.
/// - Conditional: of A's distinct days t in the shared history with a complete window, the
///   fraction whose window holds at least one day of B.
/// - Baseline: of ALL days t in the shared history with a complete window, the fraction whose
///   window holds at least one day of B. That is, the chance that B shows up in N days starting
///   from a random day of the shared history: the same measurement without "after A".
/// - Lift: conditional / baseline.
/// A pair is reported only when each project has at least `minimumDays` distinct days inside the
/// shared history, the baseline is above zero, B followed A at least `minimumSupport` times, and
/// the lift is at least `minimumLift` (a ratio near 1 says nothing; long windows over frequent
/// projects would otherwise fill the list with 1.0× pairs).
public enum RelatedProjects {
    public static let windows = [1, 2, 3, 7]
    public static let minimumDays = 10
    public static let minimumSupport = 3
    public static let limit = 10
    public static let minimumLift = 1.1

    public static func analyze(_ inputs: [RelatedInput], window: Int, today: LocalDay) -> RelatedAnalysis {
        let tracks = inputs.map { Track($0, today: today) }
        let short = tracks.filter { $0.days.count < minimumDays }.map(\.input.id)
        var pairs: [RelatedPair] = []
        for a in tracks where a.days.count >= minimumDays {
            for b in tracks where b.input.id != a.input.id && b.days.count >= minimumDays {
                if let pair = pair(a, b, window: window, today: today), pair.hits >= minimumSupport,
                   pair.lift >= minimumLift { pairs.append(pair) }
            }
        }
        pairs.sort { ($0.lift, $0.hits) > ($1.lift, $1.hits)
            || (($0.lift, $0.hits) == ($1.lift, $1.hits) && ($0.fromName, $0.toName) < ($1.fromName, $1.toName)) }
        return RelatedAnalysis(pairs: Array(pairs.prefix(limit)), notEnoughData: short)
    }

    /// The counts for A -> B, whatever the support; nil without enough shared data (see the type).
    public static func pair(from a: RelatedInput, to b: RelatedInput, window: Int, today: LocalDay) -> RelatedPair? {
        pair(Track(a, today: today), Track(b, today: today), window: window, today: today)
    }

    // MARK: - Private

    /// A project's distinct day ordinals up to today, sorted.
    private struct Track {
        let input: RelatedInput
        let days: [Int]

        init(_ input: RelatedInput, today: LocalDay) {
            self.input = input
            days = Array(Set(input.days.map(\.ordinal).filter { $0 <= today.ordinal })).sorted()
        }
    }

    private static func pair(_ a: Track, _ b: Track, window n: Int, today: LocalDay) -> RelatedPair? {
        guard n > 0, let firstA = a.days.first, let firstB = b.days.first else { return nil }
        let start = max(firstA, firstB)
        let end = today.ordinal
        let lastStart = end - n
        guard lastStart >= start,
              a.days.count(where: { $0 >= start }) >= minimumDays,
              b.days.count(where: { $0 >= start }) >= minimumDays else { return nil }

        // prefix[i] = days of B in start ... start + i - 1, so B days in (t, t+n] = prefix[t+n-start+1] - prefix[t-start+1].
        let length = end - start + 1
        var prefix = [Int](repeating: 0, count: length + 1)
        var isB = [Bool](repeating: false, count: length)
        for d in b.days where d >= start { isB[d - start] = true }
        for i in 0..<length { prefix[i + 1] = prefix[i] + (isB[i] ? 1 : 0) }
        func targetFollows(_ t: Int) -> Bool { prefix[t + n - start + 1] - prefix[t - start + 1] > 0 }

        var windowsWithTarget = 0
        for t in start...lastStart where targetFollows(t) { windowsWithTarget += 1 }
        guard windowsWithTarget > 0 else { return nil }
        let anchorDays = a.days.filter { $0 >= start && $0 <= lastStart }
        guard !anchorDays.isEmpty else { return nil }
        return RelatedPair(
            fromID: a.input.id, fromName: a.input.name, toID: b.input.id, toName: b.input.name, window: n, start: LocalDay(ordinal: start),
            anchors: anchorDays.count, hits: anchorDays.count(where: targetFollows),
            windows: lastStart - start + 1, windowsWithTarget: windowsWithTarget)
    }
}
