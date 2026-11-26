import Foundation
import SwiftData

public enum ProjectServiceError: Error, Equatable {
    case emptyName
    case typeLockedByData
    case ratingMaxLockedByData
    case fieldHasData
}

@MainActor
public struct ProjectService {
    public nonisolated static let paletteCount = 10

    private let context: ModelContext
    /// False while `ProjectDraft` batches a whole editor session into one save.
    private let savesImmediately: Bool
    private let save: () throws -> Void

    public init(context: ModelContext) {
        self.context = context
        savesImmediately = true
        save = Self.saving(context)
    }

    /// Tests only: `save` stands in for `context.save()` so a refused save can be simulated.
    @_spi(Testing)
    public init(context: ModelContext, save: @escaping () throws -> Void) {
        self.context = context
        savesImmediately = true
        self.save = save
    }

    /// A service whose mutations stay pending until the caller saves (or rolls back).
    init(context: ModelContext, savesImmediately: Bool) {
        self.context = context
        self.savesImmediately = savesImmediately
        save = Self.saving(context)
    }

    /// Saves, or on failure throws with the context rolled back, so nothing stays pending and a
    /// retry cannot write the same change twice. Does nothing while a draft batches the changes.
    private func commit() throws {
        guard savesImmediately else { return }
        do {
            try save()
        } catch {
            context.rollbackResolvingRelationships()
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
        let project = Project()
        project.name = trimmed
        project.sortIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
        project.colorIndex = Self.nextColorIndex(existing.map(\.colorIndex))
        context.insert(project)
        try commit()
        return project
    }

    /// The color a new project would get: the smallest unused palette index, then the least used.
    public func suggestedColorIndex() throws -> Int {
        Self.nextColorIndex(try context.fetch(FetchDescriptor<Project>()).map(\.colorIndex))
    }

    public func rename(_ project: Project, to name: String) throws {
        project.name = try Self.trimmed(name)
        try commit()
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
        for (index, project) in projects.enumerated() { project.sortIndex = index }
        try commit()
    }

    public func setArchived(_ project: Project, _ archived: Bool) throws {
        project.isArchived = archived
        try commit()
    }

    /// Cascades to the project's fields, entries and values.
    public func delete(_ project: Project) throws {
        context.delete(project)
        try commit()
    }

    // MARK: - Fields

    @discardableResult
    public func addField(to project: Project, name: String, type: FieldType) throws -> FieldDefinition {
        let trimmed = try Self.trimmed(name)
        let field = FieldDefinition()
        field.name = trimmed
        field.type = type
        field.sortIndex = ((project.fields ?? []).map(\.sortIndex).max() ?? -1) + 1
        context.insert(field)
        field.project = project
        try commit()
        return field
    }

    public func hasData(_ field: FieldDefinition) -> Bool {
        !(field.values ?? []).isEmpty
    }

    public func changeType(of field: FieldDefinition, to type: FieldType) throws {
        guard !hasData(field) else { throw ProjectServiceError.typeLockedByData }
        field.type = type
        try commit()
    }

    /// 5 or 10 (anything from 10 up is 10). Locked once the field has data: stored ratings would
    /// change meaning.
    public func changeRatingMax(of field: FieldDefinition, to max: Int) throws {
        guard !hasData(field) else { throw ProjectServiceError.ratingMaxLockedByData }
        field.ratingMax = max >= 10 ? 10 : 5
        try commit()
    }

    /// A field with data must be disabled instead (`isDisabled = true`), which keeps its history.
    public func deleteField(_ field: FieldDefinition) throws {
        guard !hasData(field) else { throw ProjectServiceError.fieldHasData }
        context.delete(field)
        try commit()
    }

    public func reorderFields(_ fields: [FieldDefinition]) throws {
        for (index, field) in fields.enumerated() { field.sortIndex = index }
        try commit()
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
        field.options = options   // reassign: in-place mutation of a Codable attribute may not be tracked
        try commit()
        return option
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
        field.options = options
        try commit()
    }

    public func renameOption(_ optionID: UUID, in field: FieldDefinition, to label: String) throws {
        let trimmed = try Self.trimmed(label)
        var options = field.options
        guard let index = options.firstIndex(where: { $0.id == optionID }) else { return }
        options[index].label = trimmed
        field.options = options
        try commit()
    }

    /// Puts the options in the order of `ids`; options not listed keep their relative order after
    /// the listed ones. A scale's order is its levels, so it is locked once the field has data.
    public func reorderOptions(of field: FieldDefinition, to ids: [UUID]) throws {
        guard !(field.type == .scale && hasData(field)) else { throw ProjectServiceError.fieldHasData }
        let byID = Dictionary(field.options.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = Set(ids)
        field.options = ids.compactMap { byID[$0] } + field.options.filter { !listed.contains($0.id) }
        try commit()
    }

    public func activeOptions(of field: FieldDefinition) -> [FieldOption] {
        field.options.filter { !$0.isRemoved }
    }

    // MARK: - Private

    private static func saving(_ context: ModelContext) -> () throws -> Void {
        { try context.save() }
    }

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
