import EventLogCore
import SwiftUI

/// Shared by the project tile and the "New project" tile so a row of them is one height.
private enum TileMetrics {
    static let minHeight: CGFloat = 84
    static let maxMinHeight: CGFloat = 120
}

/// An invisible stand-in for a project tile's content (header, one-line name, status line), so the
/// "New project" tile grows with text size exactly as a project tile does and stays the same height.
private struct ProjectTileSizer: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Circle().frame(width: 8, height: 8)
            Text(verbatim: "Ag").scaledFont(18, weight: .semibold, relativeTo: .headline).padding(.top, 10)
            Text(verbatim: "Ag").scaledFont(13, weight: .medium, relativeTo: .footnote).padding(.top, 3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hidden()
        .accessibilityHidden(true)
    }
}

struct ProjectTile: View {
    let project: Project
    let summary: ProjectSummary
    /// 84 at the default text size (header, one-line name and status), growing with large text but
    /// never past 120, so a screen still shows two tiles at the largest accessibility size. The
    /// content makes the tile taller if it must; "New project" uses the same minimum.
    @ScaledMetric(relativeTo: .body) private var scaledMinHeight: CGFloat = TileMetrics.minHeight
    private var minHeight: CGFloat { min(scaledMinHeight, TileMetrics.maxMinHeight) }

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
            // The name block hangs from the same spot under the header in every tile, so names
            // line up across a row whatever the neighbour's name or status looks like.
            Text(project.name)
                .scaledFont(18, weight: .semibold, relativeTo: .headline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            TileStatusLine(relative: relative)
                .padding(.top, 3)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    @ScaledMetric(relativeTo: .body) private var scaledMinHeight: CGFloat = TileMetrics.minHeight
    private var minHeight: CGFloat { min(scaledMinHeight, TileMetrics.maxMinHeight) }

    var body: some View {
        // The sizer is the tallest layer, so the tile is never shorter than a project tile with a
        // one-line name, at any text size.
        ZStack {
            ProjectTileSizer()
            VStack(spacing: 2) {
                Image(systemName: "plus").scaledFont(22, weight: .light, relativeTo: .title2)
                Text("New project")
                    .scaledFont(12, relativeTo: .caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(.horizontal, 8)
        }
        .foregroundStyle(Theme.textMuted)
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.tile)
                .strokeBorder(Theme.tileDash, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .contentShape(.rect(cornerRadius: Theme.Radius.tile))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("New project"))
        .accessibilityAddTraits(.isButton)
    }
}
