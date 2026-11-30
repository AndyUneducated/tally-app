import Foundation
import SwiftData

extension ProjectDraft {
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
