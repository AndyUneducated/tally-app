import EventLogCore
import SwiftUI

extension StatusText {
    /// The localized status for a relative day: "Today", "Never", "3" + "days ago".
    init(_ relative: RelativeDay) {
        self.init(
            relativeDay: relative,
            todayWord: String(localized: "Today"),
            notYetWord: String(localized: "Never"),
            daysAgoFormat: { $0 == 1 ? String(localized: "relative.dayAgo") : String(localized: "relative.daysAgo") })
    }
}

/// A project's status on a tile or the detail card. Only digits are monospaced; words use the
/// normal font. The first part is large, what follows it is small. Reads as one phrase
/// ("3 days ago") to VoiceOver and UI tests: the caller puts `StatusText.plainText` on its own element.
extension RelativeDay {
    fileprivate var isDaysAgo: Bool {
        if case .daysAgo = self { true } else { false }
    }
}

struct StatusLine: View {
    let relative: RelativeDay
    /// Point size of the first part at the default text size.
    var bigSize: CGFloat = 26
    var smallSize: CGFloat = 11

    var body: some View {
        let parts = StatusText(relative).parts
        // Chinese writes the digit and its unit together ("3天前"); English keeps a space.
        let gap: CGFloat = Self.isChinese && relative.isDaysAgo ? 0 : 4
        // Every status is at least as tall as the tallest one-line variant (the hidden reference),
        // so the project names above it line up across a row of tiles.
        ZStack(alignment: .topLeading) {
            tallestLine
            // The parts wrap onto two lines rather than shrink or truncate.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: gap) { partViews(parts) }
                VStack(alignment: .leading, spacing: 0) { partViews(parts) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static var isChinese: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
    }

    /// Invisible: a proportional and a monospaced line at the large size, which sets the minimum height.
    private var tallestLine: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: "Ag").scaledFont(bigSize, weight: .semibold, relativeTo: .title)
            Text(verbatim: "0").scaledFont(bigSize, weight: .semibold, design: .monospaced, relativeTo: .title)
        }
        .hidden()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func partViews(_ parts: [StatusText.Part]) -> some View {
        ForEach(parts.indices, id: \.self) { index in
            let isBig = index == 0
            switch parts[index] {
            case .number(let text):
                Text(verbatim: text)
                    .scaledFont(isBig ? bigSize : smallSize, weight: isBig ? .semibold : .medium,
                                design: .monospaced, relativeTo: isBig ? .title : .caption)
                    .foregroundStyle(isBig ? Theme.textPrimary : Theme.textMuted)
                    .lineLimit(1)
            case .word(let text):
                if isBig {
                    Text(verbatim: text)
                        .scaledFont(relative == .never ? bigSize * 0.75 : bigSize, weight: relative == .never ? .medium : .semibold,
                                    relativeTo: .title)
                        .foregroundStyle(relative == .never ? Theme.textSecondary : Theme.textPrimary)
                        .lineLimit(1)
                } else {
                    Text(verbatim: text)
                        .scaledFont(smallSize, weight: .medium, relativeTo: .caption)
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                }
            }
        }
    }
}

/// The status on a home tile: one small secondary line under the project name. Digits stay
/// monospaced, words proportional, both at the same small size and in the secondary color.
struct TileStatusLine: View {
    let relative: RelativeDay
    var size: CGFloat = 13

    var body: some View {
        let parts = StatusText(relative).parts
        // Chinese writes the digit and its unit together ("3天前"); English keeps a space.
        let isChinese = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
        let gap: CGFloat = isChinese && relative.isDaysAgo ? 0 : 4
        HStack(alignment: .firstTextBaseline, spacing: gap) {
            ForEach(parts.indices, id: \.self) { index in
                switch parts[index] {
                case .number(let text):
                    Text(verbatim: text).scaledFont(size, weight: .medium, design: .monospaced, relativeTo: .footnote)
                case .word(let text):
                    Text(verbatim: text).scaledFont(size, weight: .medium, relativeTo: .footnote)
                }
            }
        }
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
