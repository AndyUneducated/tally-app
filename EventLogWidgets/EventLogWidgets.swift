import AppIntents
import EventLogCore
import SwiftData
import SwiftUI
import WidgetKit

struct ProjectWidgetEntry: TimelineEntry {
    let date: Date
    /// nil when there is no unarchived project.
    let project: ProjectEntity?
    let daysSinceLast: Int?
    /// The project has required fields: one tap cannot log it, so the widget opens the app instead.
    var needsDetails = false
}

struct ProjectWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProjectWidgetEntry {
        ProjectWidgetEntry(date: .now, project: ProjectEntity(id: UUID(), name: String(localized: "Project")), daysSinceLast: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (ProjectWidgetEntry) -> Void) {
        Task { @MainActor in completion(Self.currentEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<ProjectWidgetEntry>) -> Void) {
        Task { @MainActor in
            completion(Timeline(entries: [Self.currentEntry()], policy: .after(Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400))))
        }
    }

    /// Reads through a fresh context each time: a long-lived one could keep serving rows from
    /// before the app's latest writes.
    @MainActor
    private static func currentEntry() -> ProjectWidgetEntry {
        guard let container = try? SharedStore.container() else {
            return ProjectWidgetEntry(date: .now, project: nil, daysSinceLast: nil)
        }
        let context = ModelContext(container)
        guard let project = try? ProjectService(context: context).activeProjects().first
        else { return ProjectWidgetEntry(date: .now, project: nil, daysSinceLast: nil) }
        let summary = ProjectSummary(project: project, today: .today())
        return ProjectWidgetEntry(
            date: .now, project: ProjectEntity(id: project.id, name: project.name),
            daysSinceLast: summary.daysSinceLast,
            needsDetails: !EntryService(context: context).requiredFields(of: project).isEmpty)
    }
}

struct ProjectWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ProjectWidgetEntry

    var body: some View {
        if family == .accessoryRectangular {
            lockScreenBody
        } else {
            homeScreenBody
        }
    }

    /// Lock screen: name, days since last, and the same interactive Log button.
    @ViewBuilder private var lockScreenBody: some View {
        if let project = entry.project {
            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.headline)
                    .lineLimit(1)
                if entry.daysSinceLast == 0 {
                    Text("Today")
                        .font(.caption2)
                } else if let days = entry.daysSinceLast {
                    Text("\(days) days since last")
                        .font(.caption2.monospacedDigit())
                } else {
                    Text("Not logged yet")
                        .font(.caption2)
                }
                logControl(for: project, fillsWidth: false)
            }
            .widgetURL(entry.needsDetails ? LogLink.url(projectID: project.id) : nil)
        } else {
            Text("No projects yet")
                .font(.caption)
        }
    }

    @ViewBuilder private var homeScreenBody: some View {
        if let project = entry.project {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(.headline)
                    .lineLimit(1)
                if entry.daysSinceLast == 0 {
                    Text("Today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let days = entry.daysSinceLast {
                    Text("\(days) days since last")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not logged yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                logControl(for: project, fillsWidth: true)
            }
            .widgetURL(entry.needsDetails ? LogLink.url(projectID: project.id) : nil)
        } else {
            Text("No projects yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension ProjectWidgetView {
    /// One tap logs through the intent; a project with required fields cannot be logged that way,
    /// so its "Log" is a plain label and the whole widget opens the app (`widgetURL`), which asks
    /// for the required fields.
    @ViewBuilder func logControl(for project: ProjectEntity, fillsWidth: Bool) -> some View {
        if entry.needsDetails {
            Label("Log", systemImage: "plus.circle.fill")
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: fillsWidth ? 34 : nil)
                .foregroundStyle(.tint)
                .overlay { if fillsWidth { Capsule().stroke(.tint, lineWidth: 1) } }
                .accessibilityHint(Text("Opens the app to fill in the details"))
        } else if fillsWidth {
            Button(intent: LogEntryIntent(project: project)) {
                Label("Log", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Button(intent: LogEntryIntent(project: project)) {
                Label("Log", systemImage: "plus.circle.fill")
            }
        }
    }
}

struct EventLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EventLogWidget", provider: ProjectWidgetProvider()) { entry in
            ProjectWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quick log")
        .description("Log a project with one tap.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

@main
struct EventLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        EventLogWidget()
    }
}
