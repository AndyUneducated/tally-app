import AppIntents
import EventLogCore
import SwiftUI
import WidgetKit

/// Up to four projects, each its own tappable cell: name, status and a Log button. A plain project
/// logs in place; one with required fields links into the app's required-fields sheet.
struct MediumWidgetView: View {
    let entry: ProjectWidgetEntry

    var body: some View {
        if entry.projects.isEmpty {
            NothingToShow(isUnavailable: entry.isUnavailable)
        } else {
            Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(rows[row]) { Cell(project: $0) }
                        if rows[row].count == 1 { Color.clear }
                    }
                }
            }
        }
    }

    private var rows: [[WidgetProject]] {
        stride(from: 0, to: entry.projects.count, by: 2).map { Array(entry.projects[$0..<min($0 + 2, entry.projects.count)]) }
    }

    private struct Cell: View {
        let project: WidgetProject

        var body: some View {
            if project.needsDetails {
                Link(destination: LogLink.url(projectID: project.id)) { content }
                    .accessibilityHint(Text("Opens the app to fill in the details"))
            } else {
                // The whole cell logs, not only its small plus.
                Button(intent: LogEntryIntent(project: project.entity)) { content }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Log"))
            }
        }

        private var content: some View {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        // Explicit: inside a `Link` (a project with required fields) the text
                        // would otherwise take the accent colour.
                        .foregroundStyle(Color.primary)
                    DaysSinceText(project: project, font: .caption2)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(.rect)
        }
    }
}
