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
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(relative.bigText)
                    .font(relative.isNever ? .system(size: 14) : Theme.numberFont)
                    .foregroundStyle(relative.isNever ? Theme.textSecondary : Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !relative.unitText.isEmpty {
                    Text(relative.unitText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                }
            }
        }
        .padding(12)
        .frame(height: 112)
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

/// The dashed "New" tile.
struct NewProjectTile: View {
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "plus").font(.system(size: 22, weight: .light))
            Text("New").font(.system(size: 12))
        }
        .foregroundStyle(Theme.textMuted)
        .frame(height: 112)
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
