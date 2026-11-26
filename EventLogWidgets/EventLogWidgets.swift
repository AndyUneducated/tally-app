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
}

struct ProjectWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProjectWidgetEntry {
        ProjectWidgetEntry(date: .now, project: ProjectEntity(id: UUID(), name: "Test"), daysSinceLast: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (ProjectWidgetEntry) -> Void) {
        Task { @MainActor in completion(Self.currentEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<ProjectWidgetEntry>) -> Void) {
        Task { @MainActor in
            completion(Timeline(entries: [Self.currentEntry()], policy: .after(Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400))))
        }
    }

    @MainActor
    private static func currentEntry() -> ProjectWidgetEntry {
        guard let context = try? SharedStore.context(),
              let project = try? ProjectService(context: context).activeProjects().first
        else { return ProjectWidgetEntry(date: .now, project: nil, daysSinceLast: nil) }
        let summary = ProjectSummary(project: project, today: .today())
        return ProjectWidgetEntry(
            date: .now, project: ProjectEntity(id: project.id, name: project.name),
            daysSinceLast: summary.daysSinceLast)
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
                if let days = entry.daysSinceLast {
                    Text("\(days) days since last")
                        .font(.caption2.monospacedDigit())
                } else {
                    Text("Not logged yet")
                        .font(.caption2)
                }
                Button(intent: LogEntryIntent(project: project)) {
                    Label("Log", systemImage: "plus.circle.fill")
                }
            }
        } else {
            Text("No project yet")
                .font(.caption)
        }
    }

    @ViewBuilder private var homeScreenBody: some View {
        if let project = entry.project {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(.headline)
                    .lineLimit(1)
                if let days = entry.daysSinceLast {
                    Text("\(days) days since last")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not logged yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(intent: LogEntryIntent(project: project)) {
                    Label("Log", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            Text("No project yet")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct EventLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EventLogWidget", provider: ProjectWidgetProvider()) { entry in
            ProjectWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quick Log")
        .description("Log your first project with one tap.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

@main
struct EventLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        EventLogWidget()
    }
}
