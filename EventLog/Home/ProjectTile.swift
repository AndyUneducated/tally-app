import EventLogCore
import SwiftUI

extension RelativeDay {
    /// The large monospaced part: "3", "Today", "Not yet".
    var bigText: String {
        switch self {
        case .never: String(localized: "Not yet")
        case .today: String(localized: "Today")
        case .daysAgo(let days): "\(days)"
        }
    }

    var isNever: Bool {
        if case .never = self { true } else { false }
    }

    /// The small unit beside it: "days ago" (singular for 1; English is the only language that differs), "×2", or nothing.
    var unitText: String {
        switch self {
        case .never: ""
        case .today(let count): count > 1 ? "×\(count)" : ""
        case .daysAgo(let days): days == 1 ? String(localized: "relative.dayAgo") : String(localized: "relative.daysAgo")
        }
    }

    /// One phrase for VoiceOver and tests: "Today ×2", "3 days ago".
    var spokenText: String {
        [bigText, unitText].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct ProjectTile: View {
    let project: Project
    let summary: ProjectSummary
    /// 112 at the default text size; the tile only ever grows, so large text never overlaps.
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 112

    var body: some View {
        let relative = RelativeDay(summary: summary)
        let color = Theme.projectColor(project.colorIndex)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Circle().fill(color).frame(width: 8, height: 8)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    ForEach(summary.lastSevenDays.indices, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(summary.lastSevenDays[index] ? color : Theme.dotOff)
                            .frame(width: 6, height: 6)
                    }
                }
            }
            Spacer(minLength: 0)
            Text(project.name)
                .scaledFont(14, weight: .medium, relativeTo: .subheadline)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            // The number and its unit wrap onto two lines rather than shrink or truncate.
            ViewThatFits(in: .horizontal) {
                numberLine(relative)
                VStack(alignment: .leading, spacing: 0) { numberLine(relative) }
            }
        }
        .padding(12)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.tileBorder, lineWidth: 1))
        .contentShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(project.name)
        .accessibilityValue(relative.spokenText)
        .accessibilityAddTraits(.isButton)
    }
}

extension ProjectTile {
    @ViewBuilder fileprivate func numberLine(_ relative: RelativeDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(relative.bigText)
                .modifier(BigTextFont(isNever: relative.isNever))
                .foregroundStyle(relative.isNever ? Theme.textSecondary : Theme.textPrimary)
                .lineLimit(1)
            if !relative.unitText.isEmpty {
                Text(relative.unitText)
                    .scaledFont(11, weight: .medium, relativeTo: .caption)
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
        }
    }
}

/// "Not yet" is plain text; a day count or "Today" is the big monospaced number.
private struct BigTextFont: ViewModifier {
    let isNever: Bool
    func body(content: Content) -> some View {
        if isNever {
            content.scaledFont(14, relativeTo: .subheadline)
        } else {
            content.scaledNumberFont()
        }
    }
}

/// The dashed "New" tile.
struct NewProjectTile: View {
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 112

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "plus").scaledFont(22, weight: .light, relativeTo: .title2)
            Text("New").scaledFont(12, relativeTo: .caption)
        }
        .foregroundStyle(Theme.textMuted)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Theme.tileDash, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .contentShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("New"))
        .accessibilityAddTraits(.isButton)
    }
}
