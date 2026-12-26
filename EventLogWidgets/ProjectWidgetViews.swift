import AppIntents
import EventLogCore
import SwiftUI
import WidgetKit

/// Small (home screen), rectangular and circular (lock screen): one project.
struct ProjectWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ProjectWidgetEntry

    var body: some View {
        ProjectWidgetFace(project: entry.projects.first, family: family, isUnavailable: entry.isUnavailable)
    }
}

/// The single-project widget for a given family (the render tests pass the family directly).
struct ProjectWidgetFace: View {
    let project: WidgetProject?
    let family: WidgetFamily
    var isUnavailable = false

    var body: some View {
        if let project {
            switch family {
            case .accessoryCircular: circular(project)
            case .accessoryRectangular: rectangular(project)
            default: small(project)
            }
        } else {
            NothingToShow(isUnavailable: isUnavailable)
        }
    }

    private func rectangular(_ project: WidgetProject) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name)
                .font(.headline)
                .lineLimit(1)
            DaysSinceText(project: project, font: .caption2)
            LogControl(project: project, fillsWidth: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(project.needsDetails ? LogLink.url(projectID: project.id) : nil)
    }

    private func small(_ project: WidgetProject) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Two lines fit above the button: a long name wraps instead of truncating.
            Text(project.name)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.9)
            DaysSinceText(project: project, font: .caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            LogControl(project: project, fillsWidth: true)
        }
        .widgetURL(project.needsDetails ? LogLink.url(projectID: project.id) : nil)
    }

    /// The project's first letter over the days since last; a tap logs, or opens the
    /// app for a project with required fields.
    @ViewBuilder private func circular(_ project: WidgetProject) -> some View {
        let face = ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(project.initial).font(.caption2.weight(.semibold))
                Text(project.daysSinceLast.map(String.init) ?? "–")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .minimumScaleFactor(0.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(project.name))
        .accessibilityValue(DaysSinceText(project: project, font: .body).text)
        if project.needsDetails {
            face.widgetURL(LogLink.url(projectID: project.id))
        } else {
            Button(intent: LogEntryIntent(project: project.entity)) { face }
                .buttonStyle(.plain)
        }
    }
}

/// Why there is no project to show.
struct NothingToShow: View {
    let isUnavailable: Bool

    var body: some View {
        Text(isUnavailable ? "Can't load right now" : "No projects yet")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct DaysSinceText: View {
    let project: WidgetProject
    let font: Font

    var body: some View { text.font(font.monospacedDigit()) }

    /// Also what VoiceOver says for the circular widget.
    var text: Text {
        guard let days = project.daysSinceLast else { return Text("Not logged yet") }
        if days > 0 { return Text("\(days) days since last") }
        return project.todayCount > 1 ? Text("Today ×\(project.todayCount)") : Text("Today")
    }
}

/// One tap logs through the intent; a project with required fields cannot be logged that way, so
/// its "Log" is a plain label and the surrounding link (`widgetURL`, or a `Link` in the medium
/// widget) opens the app, which shows the required-fields sheet.
struct LogControl: View {
    let project: WidgetProject
    let fillsWidth: Bool

    var body: some View {
        if project.needsDetails {
            Label("Log", systemImage: "plus.circle.fill")
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: fillsWidth ? 34 : nil)
                .foregroundStyle(.tint)
                .overlay { if fillsWidth { Capsule().stroke(.tint, lineWidth: 1) } }
                .accessibilityHint(Text("Opens the app to fill in the details"))
        } else if fillsWidth {
            Button(intent: LogEntryIntent(project: project.entity)) {
                Label("Log", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Button(intent: LogEntryIntent(project: project.entity)) {
                Label("Log", systemImage: "plus.circle.fill")
            }
        }
    }
}
