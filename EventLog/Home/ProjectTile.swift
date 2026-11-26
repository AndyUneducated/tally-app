import EventLogCore
import SwiftUI

struct ProjectTile: View {
    let project: Project
    let summary: ProjectSummary
    /// 112 at the default text size, growing with large text but never past 150, so a screen still
    /// shows two tiles at the largest accessibility size. The content makes the tile taller if it must.
    @ScaledMetric(relativeTo: .body) private var scaledMinHeight: CGFloat = 112
    private var minHeight: CGFloat { min(scaledMinHeight, 150) }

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
            StatusLine(relative: relative)
        }
        .padding(12)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: .rect(cornerRadius: Theme.Radius.tile))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(Theme.tileBorder, lineWidth: 1))
        .contentShape(.rect(cornerRadius: Theme.Radius.tile))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(project.name)
        .accessibilityValue(StatusText(relative).plainText)
        .accessibilityAddTraits(.isButton)
    }
}

/// The dashed "New project" tile.
struct NewProjectTile: View {
    @ScaledMetric(relativeTo: .body) private var scaledMinHeight: CGFloat = 112
    private var minHeight: CGFloat { min(scaledMinHeight, 150) }

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "plus").scaledFont(22, weight: .light, relativeTo: .title2)
            Text("New project")
                .scaledFont(12, relativeTo: .caption)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.horizontal, 8)
        .foregroundStyle(Theme.textMuted)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.tile)
                .strokeBorder(Theme.tileDash, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .contentShape(.rect(cornerRadius: Theme.Radius.tile))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("New project"))
        .accessibilityAddTraits(.isButton)
    }
}
