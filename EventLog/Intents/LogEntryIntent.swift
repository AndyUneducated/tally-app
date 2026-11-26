import AppIntents
import EventLogCore
import SwiftData
import WidgetKit

// Compiled into both the app and the widget extension (the widget button runs `LogEntryIntent`).

/// One long-lived container per process: a `ModelContext` only holds its container weakly, so the
/// container must outlive every context taken from it.
enum SharedStore {
    @MainActor private static var cached: ModelContainer?

    /// Tests inject an in-memory container (and must keep it alive); nil restores the real store.
    @MainActor
    static func install(_ container: ModelContainer?) { cached = container }

    @MainActor
    static func container() throws -> ModelContainer {
        if let cached { return cached }
        let container = try Store.container()
        cached = container
        return container
    }

    @MainActor
    static func context() throws -> ModelContext {
        try container().mainContext
    }
}

struct ProjectEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Project"
    static let defaultQuery = ProjectQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProjectQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProjectEntity] {
        try Self.activeEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ProjectEntity] {
        try Self.activeEntities().filter { $0.name.localizedStandardContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProjectEntity] {
        try Self.activeEntities()
    }

    /// Unarchived projects only.
    @MainActor
    private static func activeEntities() throws -> [ProjectEntity] {
        let context = try SharedStore.context()
        return try ProjectService(context: context).activeProjects()
            .map { ProjectEntity(id: $0.id, name: $0.name) }
    }
}

struct LogEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "Log entry"
    static let description = IntentDescription("Log an entry for a project, right now.")
    static let openAppWhenRun = false

    @Parameter(title: "Project", requestValueDialog: "Which project?")
    var project: ProjectEntity

    init() {}

    init(project: ProjectEntity) {
        self.project = project
    }

    /// Logs only what one tap may log: an unarchived project with no required fields. Anything
    /// else throws, and Siri or the widget says why; nothing is written.
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.context()
        switch try EntryService(context: context).quickLog(projectID: project.id) {
        case .projectNotFound:
            throw LogEntryError.projectNotFound
        case .needsDetails(let name):
            throw LogEntryError.needsDetails(projectName: name)
        case .logged(let entry):
            WidgetCenter.shared.reloadAllTimelines()
            return .result(dialog: "Logged \(entry.project?.name ?? project.name)")
        }
    }
}

enum LogEntryError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case projectNotFound
    case needsDetails(projectName: String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .projectNotFound:
            "That project no longer exists."
        case .needsDetails(let name):
            "“\(name)” needs details. Open \(Self.appName) to log it."
        }
    }

    /// The localized display name of the running bundle (the app or the widget), never hard-coded.
    private static var appName: String {
        Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? ""
    }
}
