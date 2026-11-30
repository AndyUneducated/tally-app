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

    // Scratch parameters: the questions Siri asks for a project's required fields go through
    // them (`requestValue`), one at a time. They are never needed to run the intent.
    @Parameter(title: "Number") var answerNumber: Double?
    @Parameter(title: "Rating") var answerRating: Int?
    @Parameter(title: "Yes or no") var answerYesNo: Bool?
    @Parameter(title: "Choice") var answerChoice: String?
    @Parameter(title: "Text") var answerText: String?

    init() {}

    init(project: ProjectEntity) {
        self.project = project
    }

    /// Logs an unarchived project. With no required field that is one tap; with required fields
    /// Siri asks for each (numbers, ratings, yes/no, choices, text), and one entry is saved only
    /// after all are answered. A project with a field Siri cannot ask (multi-tag, duration) is
    /// refused, with nothing written.
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.context()
        let service = EntryService(context: context)
        switch try service.quickLog(projectID: project.id) {
        case .projectNotFound:
            throw LogEntryError.projectNotFound
        case .needsDetails(let name):
            let id = project.id
            guard let target = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })).first
            else { throw LogEntryError.projectNotFound }
            do {
                guard let entry = try await SiriDialogue.run(project: target, service: service, ask: ask)
                else { throw LogEntryError.needsDetails(projectName: name) }
                return finished(entry)
            } catch SiriDialogueError.invalid(let field) {
                throw LogEntryError.invalidAnswer(fieldName: field)
            }
        case .logged(let entry):
            return finished(entry)
        }
    }

    @MainActor
    private func finished(_ entry: Entry) -> some IntentResult & ProvidesDialog {
        WidgetCenter.shared.reloadAllTimelines()
        // The project's overdue reminder was planned from its previous entry: re-plan it now
        // rather than when the app next opens.
        if let project = entry.project, let context = entry.modelContext {
            OverdueNotifications.replan(projectID: project.id, in: context)
        }
        return .result(dialog: "Logged \(entry.project?.name ?? project.name)")
    }

    /// One question. `retry` is true when the last answer was refused, which says so first.
    @MainActor
    private func ask(_ step: AskStep, retry: Bool) async throws -> SiriAnswer {
        let name = step.fieldName
        switch step.kind {
        case .number(let unit):
            let dialog: IntentDialog = retry ? Self.again(name)
                : unit.map { "What is “\(name)” (in \($0))?" } ?? "What is “\(name)”?"
            return .number(try await $answerNumber.requestValue(dialog))
        case .count:
            return .number(try await $answerNumber.requestValue(retry ? Self.again(name) : "How many for “\(name)”?"))
        case .rating(let max):
            let dialog: IntentDialog = retry ? "That doesn't fit “\(name)”. Please answer again, from 1 to \(max)."
                : "Rate “\(name)” from 1 to \(max)."
            return .number(Double(try await $answerRating.requestValue(dialog)))
        case .boolean:
            return .bool(try await $answerYesNo.requestValue(retry ? Self.again(name) : "“\(name)”: yes or no?"))
        case .text:
            return .text(try await $answerText.requestValue(retry ? Self.again(name) : "What is “\(name)”?"))
        case .choice(let options):
            return .choice(try await $answerChoice.requestDisambiguation(
                among: options.map(\.label), dialog: retry ? Self.again(name) : "Which one for “\(name)”?"))
        }
    }

    private static func again(_ name: String) -> IntentDialog {
        "That doesn't fit “\(name)”. Please answer again."
    }
}

enum LogEntryError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case projectNotFound
    case needsDetails(projectName: String)
    case invalidAnswer(fieldName: String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .projectNotFound:
            "That project no longer exists."
        case .needsDetails(let name):
            "“\(name)” needs details. Open \(Self.appName) to log it."
        case .invalidAnswer(let name):
            "That isn't a valid answer for “\(name)”. Nothing was logged."
        }
    }

    /// The localized display name of the running bundle (the app or the widget), never hard-coded.
    private static var appName: String {
        Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? ""
    }
}
