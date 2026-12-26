import Foundation
import SwiftData

public enum ProjectServiceError: Error, Equatable {
    case emptyName
    case typeLockedByData
    case ratingMaxLockedByData
    case fieldHasData
}

public struct ProjectService {
    public static let paletteCount = 10

    private let context: ModelContext
    /// Set while `ProjectDraft` batches a whole editor session into one save: every change is
    /// recorded there and nothing is saved here.
    private let draftJournal: WriteJournal?
    private let save: (ModelContext) throws -> Void

    public init(context: ModelContext) {
        self.context = context
        draftJournal = nil
        save = { try $0.save() }
    }

    #if DEBUG
    /// Tests only (not in release builds): `save` stands in for `ModelContext.save()` (of this
    /// context, or of the short-lived one a deletion goes through) so a refused save can be simulated.
    @_spi(Testing)
    public init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) {
        self.context = context
        draftJournal = nil
        self.save = save
    }
    #endif

    /// A service whose changes stay pending (recorded in `journal`) until the caller saves.
    init(context: ModelContext, draftJournal: WriteJournal) {
        self.context = context
        self.draftJournal = draftJournal
        save = { try $0.save() }
    }

    /// The journal one write records into: the draft's, or a fresh one.
    private func journal() -> WriteJournal { draftJournal ?? WriteJournal() }

    /// Saves, or on failure undoes exactly this write (see `WriteJournal`) and throws. Does nothing
    /// while a draft batches the changes.
    private func commit(_ journal: WriteJournal) throws {
        guard draftJournal == nil else { return }
        do {
            try save(context)
        } catch {
            journal.undo(in: context)
            throw error
        }
    }

    // MARK: - Projects

    /// Names are trimmed and need not be unique. The new project goes last; its color is the
    /// smallest unused palette index, or the least-used one once the palette is exhausted.
    @discardableResult
    public func createProject(name: String) throws -> Project {
        let trimmed = try Self.trimmed(name)
        let existing = try context.fetch(FetchDescriptor<Project>())
        let journal = journal()
        let project = Project()
        project.name = trimmed
        project.sortIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
        project.colorIndex = Self.nextColorIndex(existing.map(\.colorIndex))
        context.insert(project)
        journal.inserted(project)
        try commit(journal)
        return project
    }

    /// The color a new project would get: the smallest unused palette index, then the least used.
    public func suggestedColorIndex() throws -> Int {
        Self.nextColorIndex(try context.fetch(FetchDescriptor<Project>()).map(\.colorIndex))
    }

    public func rename(_ project: Project, to name: String) throws {
        let trimmed = try Self.trimmed(name)
        let journal = journal()
        journal.willEdit(project)
        project.name = trimmed
        try commit(journal)
    }

    public func activeProjects() throws -> [Project] {
        try context.fetch(FetchDescriptor<Project>(
            predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.sortIndex)]))
    }

    public func archivedProjects() throws -> [Project] {
        try context.fetch(FetchDescriptor<Project>(
            predicate: #Predicate { $0.isArchived }, sortBy: [SortDescriptor(\.sortIndex)]))
    }

    /// Rewrites `sortIndex` to follow the array order.
    public func reorder(_ projects: [Project]) throws {
        let journal = journal()
        for (index, project) in projects.enumerated() {
            journal.willEdit(project)
            project.sortIndex = index
        }
        try commit(journal)
    }

    public func setArchived(_ project: Project, _ archived: Bool) throws {
        let journal = journal()
        journal.willEdit(project)
        project.isArchived = archived
        try commit(journal)
    }

    /// Cascades to the project's fields, entries and values. Goes through the store at once
    /// (`deleteThroughStore`); not available inside a draft.
    public func delete(_ project: Project) throws {
        try context.deleteThroughStore(project, save: save)
    }

    // MARK: - Fields

    @discardableResult
    public func addField(to project: Project, name: String, type: FieldType) throws -> FieldDefinition {
        let trimmed = try Self.trimmed(name)
        let field = FieldDefinition()
        field.name = trimmed
        field.type = type
        field.sortIndex = ((project.fields ?? []).map(\.sortIndex).max() ?? -1) + 1
        let journal = journal()
        context.insert(field)
        journal.inserted(field)
        field.project = project
        try commit(journal)
        return field
    }

    public func hasData(_ field: FieldDefinition) -> Bool {
        !(field.values ?? []).isEmpty
    }

    public func changeType(of field: FieldDefinition, to type: FieldType) throws {
        guard !hasData(field) else { throw ProjectServiceError.typeLockedByData }
        let journal = journal()
        journal.willEdit(field)
        field.type = type
        try commit(journal)
    }

    /// 5 or 10 (anything from 10 up is 10). Locked once the field has data: stored ratings would
    /// change meaning.
    public func changeRatingMax(of field: FieldDefinition, to max: Int) throws {
        guard !hasData(field) else { throw ProjectServiceError.ratingMaxLockedByData }
        let journal = journal()
        journal.willEdit(field)
        field.ratingMax = max >= 10 ? 10 : 5
        try commit(journal)
    }

    /// Deletes the field and, by cascade, its value in every entry; the entries themselves stay.
    /// (Hiding it, `isDisabled = true`, is the way to keep its history.)
    public func deleteField(_ field: FieldDefinition) throws {
        if let draftJournal {
            // Inside a draft the deletion must be part of the draft's one save, and it must be
            // undoable without a rollback: detach the field (it disappears from the project);
            // `purgeDetachedFields` deletes it once the draft has been saved.
            draftJournal.willEdit(field)
            field.project = nil
            return
        }
        try context.deleteThroughStore(field, save: save)
    }

    public func reorderFields(_ fields: [FieldDefinition]) throws {
        let journal = journal()
        for (index, field) in fields.enumerated() {
            journal.willEdit(field)
            field.sortIndex = index
        }
        try commit(journal)
    }

    /// Deletes fields a draft detached from their project (see `deleteField`). Best effort: a field
    /// left over is invisible and is purged after the next draft save.
    public func purgeDetachedFields() {
        let detached = (try? context.fetch(FetchDescriptor<FieldDefinition>(predicate: #Predicate { $0.project == nil }))) ?? []
        for field in detached { try? context.deleteThroughStore(field, save: save) }
    }

    public func activeFields(of project: Project) -> [FieldDefinition] {
        (project.fields ?? [])
            .filter { !$0.isDisabled }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    // MARK: - Options

    /// A label matching a live option (case-insensitive) returns that option; matching a removed
    /// one restores it.
    @discardableResult
    public func addOption(to field: FieldDefinition, label: String) throws -> FieldOption {
        let trimmed = try Self.trimmed(label)
        var options = field.options
        if let index = options.firstIndex(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame && !$0.isRemoved }) {
            return options[index]
        }
        let option: FieldOption
        if let index = options.firstIndex(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            options[index].isRemoved = false
            option = options[index]
        } else {
            option = FieldOption(label: trimmed)
            options.append(option)
        }
        let journal = journal()
        journal.willEdit(field)
        field.options = options   // reassign: in-place mutation of a Codable attribute may not be tracked
        try commit(journal)
        return option
    }

    /// Makes a removed option live again: this one, whatever others share its label.
    public func restoreOption(_ optionID: UUID, in field: FieldDefinition) throws {
        var options = field.options
        guard let index = options.firstIndex(where: { $0.id == optionID }), options[index].isRemoved else { return }
        options[index].isRemoved = false
        let journal = journal()
        journal.willEdit(field)
        field.options = options
        try commit(journal)
    }

    /// Soft-deletes an option an entry still references (history keeps its label); otherwise removes it.
    /// A scale's level is the option's position, so once a scale has data every removal is soft:
    /// dropping an unused level would shift the levels of the ones after it.
    public func removeOption(_ optionID: UUID, from field: FieldDefinition) throws {
        let referenced = (field.values ?? []).contains { $0.optionIDs.contains(optionID) }
            || (field.type == .scale && hasData(field))
        var options = field.options
        if referenced {
            guard let index = options.firstIndex(where: { $0.id == optionID }) else { return }
            options[index].isRemoved = true
        } else {
            options.removeAll { $0.id == optionID }
        }
        let journal = journal()
        journal.willEdit(field)
        field.options = options
        try commit(journal)
    }

    public func renameOption(_ optionID: UUID, in field: FieldDefinition, to label: String) throws {
        let trimmed = try Self.trimmed(label)
        var options = field.options
        guard let index = options.firstIndex(where: { $0.id == optionID }) else { return }
        options[index].label = trimmed
        let journal = journal()
        journal.willEdit(field)
        field.options = options
        try commit(journal)
    }

    /// Puts the options in the order of `ids`; options not listed keep their relative order after
    /// the listed ones. A scale's order is its levels: moving one changes what past entries at it
    /// count as, which is what the editor's reordering is for.
    public func reorderOptions(of field: FieldDefinition, to ids: [UUID]) throws {
        let byID = Dictionary(field.options.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = Set(ids)
        let journal = journal()
        journal.willEdit(field)
        field.options = ids.compactMap { byID[$0] } + field.options.filter { !listed.contains($0.id) }
        try commit(journal)
    }

    public func activeOptions(of field: FieldDefinition) -> [FieldOption] {
        field.options.filter { !$0.isRemoved }
    }

    // MARK: - Private


    private static func trimmed(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ProjectServiceError.emptyName }
        return trimmed
    }

    private static func nextColorIndex(_ used: [Int]) -> Int {
        var counts = [Int](repeating: 0, count: paletteCount)
        for color in used where counts.indices.contains(color) { counts[color] += 1 }
        let least = counts.min() ?? 0
        return counts.firstIndex(of: least) ?? 0
    }
}
