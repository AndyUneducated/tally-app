import AppIntents
import EventLogCore
import SwiftUI
import WidgetKit

/// Small (home screen), rectangular and circular (lock screen): one project.
struct ProjectWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ProjectWidgetEntry

    var body: some View {
        ProjectWidgetFace(project: entry.projects.first, family: family)
    }
}

/// The single-project widget for a given family (the render tests pass the family directly).
struct ProjectWidgetFace: View {
    let project: WidgetProject?
    let family: WidgetFamily

    var body: some View {
        if let project {
            switch family {
            case .accessoryCircular: circular(project)
            case .accessoryRectangular: rectangular(project)
            default: small(project)
            }
        } else {
            Text("No projects yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func rectangular(_ project: WidgetProject) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name)
                .font(.headline)
                .lineLimit(1)
            DaysSinceText(days: project.daysSinceLast, font: .caption2)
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
            DaysSinceText(days: project.daysSinceLast, font: .caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            LogControl(project: project, fillsWidth: true)
        }
        .widgetURL(project.needsDetails ? LogLink.url(projectID: project.id) : nil)
    }

    /// The project's symbol (or first letter) over the days since last; a tap logs, or opens the
    /// app for a project with required fields.
    @ViewBuilder private func circular(_ project: WidgetProject) -> some View {
        let face = ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if let symbol = project.symbolName {
                    Image(systemName: symbol).font(.caption2)
                } else {
                    Text(project.initial).font(.caption2.weight(.semibold))
                }
                Text(project.daysSinceLast.map(String.init) ?? "–")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .minimumScaleFactor(0.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(project.name))
        .accessibilityValue(DaysSinceText.spoken(project.daysSinceLast))
        if project.needsDetails {
            face.widgetURL(LogLink.url(projectID: project.id))
        } else {
            Button(intent: LogEntryIntent(project: project.entity)) { face }
                .buttonStyle(.plain)
        }
    }
}

struct DaysSinceText: View {
    let days: Int?
    let font: Font

    var body: some View {
        if days == 0 {
            Text("Today").font(font)
        } else if let days {
            Text("\(days) days since last").font(font.monospacedDigit())
        } else {
            Text("Not logged yet").font(font)
        }
    }

    static func spoken(_ days: Int?) -> Text {
        if days == 0 { return Text("Today") }
        if let days { return Text("\(days) days since last") }
        return Text("Not logged yet")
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
