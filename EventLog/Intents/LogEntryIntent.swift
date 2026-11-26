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
    static let title: LocalizedStringResource = "Log Entry"
    static let description = IntentDescription("Records one entry for a project, right now.")
    static let openAppWhenRun = false

    @Parameter(title: "Project", requestValueDialog: "Which project?")
    var project: ProjectEntity

    init() {}

    init(project: ProjectEntity) {
        self.project = project
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.context()
        let id = project.id
        let match = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id }))
        guard let target = match.first else { throw LogEntryError.projectNotFound }
        try EntryService(context: context).logNow(target)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Logged \(target.name)")
    }
}

enum LogEntryError: Error, CustomLocalizedStringResourceConvertible {
    case projectNotFound

    var localizedStringResource: LocalizedStringResource { "That project no longer exists." }
}
