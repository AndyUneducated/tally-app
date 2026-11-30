import Foundation
import SwiftData

/// An option as the editor shows it. A persisted option the user removes stays in the list, flagged,
/// so a scale keeps every level's position until the draft is applied.
public struct DraftOption: Identifiable, Equatable {
    public var id: UUID
    public var label: String
    public var isRemoved: Bool
    public let isPersisted: Bool
}

/// A field as the editor shows it: plain values, no model objects.
public struct DraftField: Identifiable, Equatable {
    public let id: UUID
    public let isPersisted: Bool
    /// Captured when the draft was made; a field with data keeps its type and cannot be deleted.
    public let hasData: Bool
    public var name: String
    public private(set) var type: FieldType
    public var isRequired = false
    public var isDisabled = false
    public var unit = ""
    public var decimals = 2
    /// 5 or 10. Locked once the field has data, like the type: changing it would rescale history.
    public private(set) var ratingMax = 5
    public private(set) var options: [DraftOption] = []

    /// A new field, not yet in the store.
    public init(name: String, type: FieldType) {
        id = UUID()
        isPersisted = false
        hasData = false
        self.name = name
        self.type = type
    }

    init(_ field: FieldDefinition, hasData: Bool) {
        id = field.id
        isPersisted = true
        self.hasData = hasData
        name = field.name
        type = field.type
        isRequired = field.isRequired
        isDisabled = field.isDisabled
        unit = field.unit ?? ""
        decimals = field.decimals
        ratingMax = field.ratingMax
        options = field.options.map { DraftOption(id: $0.id, label: $0.label, isRemoved: $0.isRemoved, isPersisted: true) }
    }

    public var canChangeType: Bool { !hasData }
    public var canChangeRatingMax: Bool { !hasData }
    public var canDelete: Bool { !hasData }
    public var usesOptions: Bool { type == .scale || type == .singleChoice || type == .multiTag }
    /// Only a scale's order means something, and only until history refers to its levels.
    public var canReorderOptions: Bool { type == .scale && !hasData }
    public var liveOptions: [DraftOption] { options.filter { !$0.isRemoved } }

    /// False (and no change) when the field has data.
    @discardableResult
    public mutating func setType(_ new: FieldType) -> Bool {
        guard canChangeType else { return false }
        type = new
        return true
    }

    /// False (and no change) when the field has data.
    @discardableResult
    public mutating func setRatingMax(_ new: Int) -> Bool {
        guard canChangeRatingMax else { return false }
        ratingMax = new
        return true
    }

    /// A blank or already-present label changes nothing; a removed label is restored.
    @discardableResult
    public mutating func addOption(label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let index = options.firstIndex(where: { sameLabel($0.label, trimmed) }) {
            guard options[index].isRemoved else { return false }
            options[index].isRemoved = false
            return true
        }
        options.append(DraftOption(id: UUID(), label: trimmed, isRemoved: false, isPersisted: false))
        return true
    }

    /// False (and no change) for a blank label or one another live option already has.
    @discardableResult
    public mutating func renameOption(id: UUID, to label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = options.firstIndex(where: { $0.id == id && !$0.isRemoved }),
              !options.contains(where: { $0.id != id && !$0.isRemoved && sameLabel($0.label, trimmed) })
        else { return false }
        options[index].label = trimmed
        return true
    }

    /// An option not in the store yet is dropped; a stored one is flagged and removed when applied
    /// (the service soft-removes it if history uses it, or if this is a scale with data).
    public mutating func removeOption(id: UUID) {
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        if options[index].isPersisted { options[index].isRemoved = true } else { options.remove(at: index) }
    }

    /// Offsets are positions among `liveOptions`. Does nothing unless `canReorderOptions`.
    public mutating func moveOptions(fromOffsets: IndexSet, toOffset: Int) {
        guard canReorderOptions else { return }
        var live = liveOptions
        move(&live, fromOffsets: fromOffsets, toOffset: toOffset)
        var next = live.makeIterator()
        for index in options.indices where !options[index].isRemoved { options[index] = next.next()! }
    }

    private func sameLabel(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
}

func move<T>(_ array: inout [T], fromOffsets: IndexSet, toOffset: Int) {
    let moving = fromOffsets.map { array[$0] }
    let before = fromOffsets.filter { $0 < toOffset }.count
    for index in fromOffsets.reversed() { array.remove(at: index) }
    array.insert(contentsOf: moving, at: toOffset - before)
}

/// Everything the project editor changes, held in memory. Nothing reaches the store until `apply`,
/// so cancelling (dropping the draft) leaves no trace; for an existing project, `apply` goes
/// through `ProjectService`, so its rules (locked types, undeletable fields with data, soft-removed
/// options) hold.
@MainActor
public struct ProjectDraft {
    public var name = ""
    public var colorIndex: Int
    public var symbolName: String?
    /// Advanced options (spec 7.2). The editor shows them only while their global switch is on;
    /// an untouched value is never written, so turning a switch off keeps what is stored.
    public var tracksTime = false
    public var predictsNext = false
    public var remindsWhenOverdue = false
    public private(set) var fields: [DraftField] = []
    /// nil for a new project.
    public let project: Project?
    private var removedFieldIDs: [UUID] = []
    private var baseline: State!

    private struct State: Equatable {
        var name: String
        var colorIndex: Int
        var symbolName: String?
        var advanced: [Bool]
        var fields: [DraftField]
        var removedFieldIDs: [UUID]
    }

    private var state: State {
        State(name: name, colorIndex: colorIndex, symbolName: symbolName,
              advanced: [tracksTime, predictsNext, remindsWhenOverdue], fields: fields, removedFieldIDs: removedFieldIDs)
    }

    /// True once anything differs from what the editor opened with.
    public var isDirty: Bool { state != baseline }

    /// A new project. `suggestedColorIndex` is what `ProjectService.suggestedColorIndex()` returns.
    public init(suggestedColorIndex: Int) {
        colorIndex = suggestedColorIndex
        project = nil
        baseline = state
    }

    /// Edits `project`; fields stay in their stored order, disabled ones included.
    public init(project: Project, service: ProjectService) {
        self.project = project
        name = project.name
        colorIndex = project.colorIndex
        symbolName = project.symbolName
        tracksTime = project.tracksTime
        predictsNext = project.predictsNext
        remindsWhenOverdue = project.remindsWhenOverdue
        fields = (project.fields ?? [])
            .sorted { $0.sortIndex < $1.sortIndex }
            .map { DraftField($0, hasData: service.hasData($0)) }
        baseline = state
    }

    /// A name, and a name on every field.
    public var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && fields.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Appends a field; nil for a blank name.
    @discardableResult
    public mutating func addField(name: String, type: FieldType) -> DraftField? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let field = DraftField(name: trimmed, type: type)
        fields.append(field)
        return field
    }

    /// Replaces the field with the same id.
    public mutating func update(_ field: DraftField) {
        guard let index = fields.firstIndex(where: { $0.id == field.id }) else { return }
        fields[index] = field
    }

    /// False (and no change) for a field with data: disable it instead.
    @discardableResult
    public mutating func removeField(id: UUID) -> Bool {
        guard let index = fields.firstIndex(where: { $0.id == id }), fields[index].canDelete else { return false }
        if fields[index].isPersisted { removedFieldIDs.append(id) }
        fields.remove(at: index)
        return true
    }

    public mutating func moveFields(fromOffsets: IndexSet, toOffset: Int) {
        move(&fields, fromOffsets: fromOffsets, toOffset: toOffset)
    }

    // MARK: - Apply

    /// Writes the draft: creates the project or updates the existing one. All or nothing: the
    /// current store is checked first, everything is written with a single save, and any error
    /// undoes exactly the changes of this apply (a `WriteJournal`, never a context rollback), so a
    /// failed Done leaves the store as it was, a retry cannot duplicate anything, and the objects
    /// Home and the editor hold stay readable. Removed fields are detached in that save and their
    /// rows purged right after it.
    @discardableResult
    public func apply(in context: ModelContext) throws -> Project {
        try apply(in: context, beforeSave: {})
    }

    func apply(in context: ModelContext, beforeSave: () throws -> Void) throws -> Project {
        let journal = WriteJournal()
        do {
            let project = try stage(in: context, journal: journal)
            try beforeSave()
            if context.hasChanges { try context.save() }
            ProjectService(context: context).purgeDetachedFields()
            return project
        } catch {
            journal.undo(in: context)
            throw error
        }
    }

    /// Makes every change in `context` without saving. Writes only what differs from the store.
    func stage(in context: ModelContext) throws -> Project {
        try stage(in: context, journal: WriteJournal())
    }

    /// As `stage(in:)`, recording every change in `journal`.
    func stage(in context: ModelContext, journal: WriteJournal) throws -> Project {
        guard canSave else { throw ProjectServiceError.emptyName }
        let service = ProjectService(context: context, draftJournal: journal)
        if let project {
            try validate(against: project, service: service)
            try write(to: project, service: service, journal: journal)
            return project
        }
        let created = try service.createProject(name: name)
        try write(to: created, service: service, journal: journal)
        return created
    }

    /// Re-reads the store (the draft's `hasData` may be stale) and throws before anything changes.
    private func validate(against project: Project, service: ProjectService) throws {
        let stored = Dictionary((project.fields ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in removedFieldIDs {
            if let field = stored[id], service.hasData(field) { throw ProjectServiceError.fieldHasData }
        }
        for draft in fields {
            guard let field = stored[draft.id], service.hasData(field) else { continue }
            if field.type != draft.type { throw ProjectServiceError.typeLockedByData }
            if field.type == .rating, field.ratingMax != draft.ratingMax { throw ProjectServiceError.ratingMaxLockedByData }
            if field.type == .scale {
                let kept = Set(draft.options.map(\.id))
                let storedOrder = field.options.map(\.id).filter(kept.contains)
                if storedOrder != draft.options.filter(\.isPersisted).map(\.id) { throw ProjectServiceError.fieldHasData }
            }
        }
    }

    private func write(to project: Project, service: ProjectService, journal: WriteJournal) throws {
        journal.willEdit(project)
        if name.trimmingCharacters(in: .whitespacesAndNewlines) != project.name { try service.rename(project, to: name) }
        if project.colorIndex != colorIndex { project.colorIndex = colorIndex }
        if project.symbolName != symbolName { project.symbolName = symbolName }
        if project.tracksTime != tracksTime { project.tracksTime = tracksTime }
        if project.predictsNext != predictsNext { project.predictsNext = predictsNext }
        if project.remindsWhenOverdue != remindsWhenOverdue { project.remindsWhenOverdue = remindsWhenOverdue }

        let stored = Dictionary((project.fields ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in removedFieldIDs {
            if let field = stored[id] { try service.deleteField(field) }
        }
        var ordered: [FieldDefinition] = []
        for draft in fields {
            if draft.isPersisted && stored[draft.id] == nil { continue }   // deleted elsewhere meanwhile
            ordered.append(try write(draft, to: project, existing: stored[draft.id], service: service, journal: journal))
        }
        let storedOrder = (project.fields ?? []).filter { !removedFieldIDs.contains($0.id) }
            .sorted { $0.sortIndex < $1.sortIndex }.map(\.id)
        // New fields are appended by `addField`; only a changed order of stored fields needs rewriting.
        if Array(ordered.map(\.id).prefix(storedOrder.count)) != storedOrder { try service.reorderFields(ordered) }
    }

    private func write(
        _ draft: DraftField, to project: Project, existing: FieldDefinition?, service: ProjectService,
        journal: WriteJournal
    ) throws -> FieldDefinition {
        let field: FieldDefinition
        if let existing {
            field = existing
            journal.willEdit(field)
            if field.type != draft.type { try service.changeType(of: field, to: draft.type) }
        } else {
            field = try service.addField(to: project, name: draft.name, type: draft.type)
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if field.name != name { field.name = name }
        if field.isRequired != draft.isRequired { field.isRequired = draft.isRequired }
        if field.isDisabled != draft.isDisabled { field.isDisabled = draft.isDisabled }
        if draft.type == .number {
            let unit = draft.unit.trimmingCharacters(in: .whitespacesAndNewlines)
            if unit != (field.unit ?? "") { field.unit = unit.isEmpty ? nil : unit }
            if draft.decimals != field.decimals { field.decimals = min(max(draft.decimals, 0), 3) }
        }
        if draft.type == .rating, draft.ratingMax != field.ratingMax {
            try service.changeRatingMax(of: field, to: draft.ratingMax)
        }
        if draft.usesOptions { try writeOptions(of: draft, to: field, service: service) }
        return field
    }

    private func writeOptions(of draft: DraftField, to field: FieldDefinition, service: ProjectService) throws {
        for option in draft.options where option.isPersisted {
            guard let stored = field.options.first(where: { $0.id == option.id }) else { continue }
            if stored.label != option.label { try service.renameOption(option.id, in: field, to: option.label) }
            if option.isRemoved && !stored.isRemoved {
                try service.removeOption(option.id, from: field)
            } else if !option.isRemoved && stored.isRemoved {
                try service.addOption(to: field, label: option.label)   // restores it
            }
        }
        var storedID: [UUID: UUID] = [:]
        for option in draft.options where !option.isPersisted && !option.isRemoved {
            storedID[option.id] = try service.addOption(to: field, label: option.label).id
        }
        if draft.canReorderOptions {
            let present = Set(field.options.map(\.id))
            let desired = draft.options.map { storedID[$0.id] ?? $0.id }.filter { present.contains($0) }
            if desired != field.options.map(\.id) { try service.reorderOptions(of: field, to: desired) }
        }
    }
}
