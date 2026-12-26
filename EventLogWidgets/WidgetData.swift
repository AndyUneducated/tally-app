import AppIntents
import EventLogCore
import SwiftData
import WidgetKit

/// One project as a widget shows it: plain values, so a timeline entry never holds a live model.
struct WidgetProject: Hashable, Identifiable {
    let id: UUID
    let name: String
    /// nil: never logged.
    let daysSinceLast: Int?
    /// Entries on the timeline entry's day, so a second tap shows that it counted.
    var todayCount = 0
    /// The project has required fields: a tap opens the app (`LogLink`) instead of logging.
    let needsDetails: Bool

    var entity: ProjectEntity { ProjectEntity(id: id, name: name) }

    /// The symbol in a circular widget, or the name's first letter.
    var initial: String { name.first.map { String($0).uppercased() } ?? "?" }
}

struct ProjectWidgetEntry: TimelineEntry {
    let date: Date
    /// Empty when there is no unarchived project. A single-project widget uses the first.
    let projects: [WidgetProject]
    /// The store could not be read (before the first unlock after a restart, say): not the same as
    /// having no projects.
    var isUnavailable = false

    /// At the last entry (midnight); soon when there was nothing to read.
    var reloadPolicy: TimelineReloadPolicy { isUnavailable ? .after(date.addingTimeInterval(15 * 60)) : .atEnd }
}

/// Small, rectangular and circular widgets: one project, the first active one by default.
struct SelectProjectIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Project"
    static let description = IntentDescription("The project this widget logs.")

    @Parameter(title: "Project")
    var project: ProjectEntity?

    init() {}
}

/// Medium widget: up to four projects, the first four active ones by default.
struct SelectProjectsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Projects"
    static let description = IntentDescription("The projects this widget logs.")

    @Parameter(title: "Projects", size: [.systemMedium: 4])
    var projects: [ProjectEntity]?

    init() {}
}

enum WidgetData {
    static let placeholderProject = WidgetProject(
        id: UUID(), name: String(localized: "Project"), daysSinceLast: 3, needsDetails: false)

    /// Entries for now and for the next local midnight, so "days since" rolls over without the
    /// app. Reads through a fresh context: a long-lived one could serve rows from before the
    /// app's latest writes.
    @MainActor
    static func entries(now: Date = .now, choose: ([Project]) -> [Project]) -> [ProjectWidgetEntry] {
        let dates = WidgetSelection.timelineDates(now: now)
        guard let container = try? SharedStore.container() else {
            return [ProjectWidgetEntry(date: now, projects: [], isUnavailable: true)]
        }
        let context = ModelContext(container)
        guard let active = try? ProjectService(context: context).activeProjects() else {
            return [ProjectWidgetEntry(date: now, projects: [], isUnavailable: true)]
        }
        let chosen = choose(active)
        let entries = EntryService(context: context)
        return dates.map { date in
            let today = LocalDay(date: date)
            return ProjectWidgetEntry(date: date, projects: chosen.map { project in
                let summary = ProjectSummary(project: project, today: today)
                return WidgetProject(
                    id: project.id, name: project.name,
                    daysSinceLast: summary.daysSinceLast, todayCount: summary.todayCount,
                    needsDetails: !entries.requiredFields(of: project).isEmpty)
            })
        }
    }
}

struct SingleProjectProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ProjectWidgetEntry {
        ProjectWidgetEntry(date: .now, projects: [WidgetData.placeholderProject])
    }

    func snapshot(for configuration: SelectProjectIntent, in context: Context) async -> ProjectWidgetEntry {
        await entries(for: configuration)[0]
    }

    func timeline(for configuration: SelectProjectIntent, in context: Context) async -> Timeline<ProjectWidgetEntry> {
        let entries = await entries(for: configuration)
        return Timeline(entries: entries, policy: entries[0].reloadPolicy)
    }

    @MainActor
    private func entries(for configuration: SelectProjectIntent) -> [ProjectWidgetEntry] {
        let preferred = configuration.project?.id
        return WidgetData.entries { active in
            WidgetSelection.project(preferred: preferred, among: active).map { [$0] } ?? []
        }
    }
}

struct MultiProjectProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ProjectWidgetEntry {
        ProjectWidgetEntry(date: .now, projects: [WidgetData.placeholderProject])
    }

    func snapshot(for configuration: SelectProjectsIntent, in context: Context) async -> ProjectWidgetEntry {
        await entries(for: configuration)[0]
    }

    func timeline(for configuration: SelectProjectsIntent, in context: Context) async -> Timeline<ProjectWidgetEntry> {
        let entries = await entries(for: configuration)
        return Timeline(entries: entries, policy: entries[0].reloadPolicy)
    }

    @MainActor
    private func entries(for configuration: SelectProjectsIntent) -> [ProjectWidgetEntry] {
        let preferred = (configuration.projects ?? []).map(\.id)
        return WidgetData.entries { WidgetSelection.projects(preferred: preferred, among: $0) }
    }
}
