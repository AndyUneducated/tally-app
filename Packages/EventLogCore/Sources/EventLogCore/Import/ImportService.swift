import Foundation
import SwiftData

/// Writes imports into the store. Every import is ONE save: if the store refuses it, the journal
/// undoes everything the import put in the context (see `WriteJournal`), so the store and every
/// object a screen holds are exactly as before.
///
/// A Since export merges by UUID: a project, field, option, entry or value whose id is already in
/// the store is left as it is (never overwritten); everything else is added.
@MainActor
public struct ImportService {
    let context: ModelContext
    private let save: (ModelContext) throws -> Void

    public init(context: ModelContext) {
        self.context = context
        save = { try $0.save() }
    }

    #if DEBUG
    /// Tests only: `save` stands in for `ModelContext.save()` so a refused save can be simulated.
    @_spi(Testing)
    public init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) {
        self.context = context
        self.save = save
    }
    #endif

    /// What `importArchive` would add; writes nothing.
    public func summarize(_ document: ExportDocument) throws -> SinceImportSummary {
        try merge(document, journal: nil)
    }

    @discardableResult
    public func importArchive(_ document: ExportDocument) throws -> SinceImportSummary {
        let journal = WriteJournal()
        let summary = try merge(document, journal: journal)
        if summary.hasChanges { try commit(journal) }
        return summary
    }

    /// Saves, or undoes everything `journal` recorded and rethrows.
    func commit(_ journal: WriteJournal) throws {
        do {
            try save(context)
        } catch {
            journal.undo(in: context)
            throw error
        }
    }

    // MARK: - Since export

    /// Counts (journal nil) or performs (journal set) the merge.
    private func merge(_ document: ExportDocument, journal: WriteJournal?) throws -> SinceImportSummary {
        try validate(document)
        var summary = SinceImportSummary()
        var projects = Dictionary(try context.fetch(FetchDescriptor<Project>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let fields = Dictionary(
            try context.fetch(FetchDescriptor<FieldDefinition>()).filter { $0.project != nil }.map { ($0.id, $0) },
            uniquingKeysWith: { a, _ in a })
        var entries = Dictionary(try context.fetch(FetchDescriptor<Entry>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var valueIDs = Set(try context.fetch(FetchDescriptor<FieldValue>()).map(\.id))
        var knownProjectIDs = Set(projects.keys)
        var knownEntryIDs = Set(entries.keys)
        var usedSorts = Set(projects.values.map(\.sortIndex))

        for p in document.projects {
            var project = projects[p.id]
            if knownProjectIDs.contains(p.id) {
                summary.existingProjects += 1
            } else {
                summary.newProjects += 1
                knownProjectIDs.insert(p.id)
                let sort = usedSorts.contains(p.sortIndex) ? (usedSorts.max() ?? -1) + 1 : p.sortIndex
                usedSorts.insert(sort)
                if let journal {
                    let model = Project()
                    model.id = p.id
                    model.name = p.name
                    model.colorIndex = p.colorIndex
                    model.symbolName = p.symbolName
                    model.sortIndex = sort
                    model.tracksTime = p.tracksTime
                    model.isArchived = p.isArchived
                    model.createdAt = ExportDates.parseTimestamp(p.createdAt)!
                    context.insert(model)
                    journal.inserted(model)
                    projects[p.id] = model
                    project = model
                }
            }

            // The fields values of this project may go to: id → (type, model when writing).
            var targets: [UUID: (type: FieldType, model: FieldDefinition?)] = [:]
            var usedFieldSorts = Set((project?.fields ?? []).map(\.sortIndex))
            for f in p.fields {
                if let existing = fields[f.id] {
                    guard existing.project?.id == p.id else { continue }
                    let known = Set(existing.options.map(\.id))
                    let added = f.options.filter { !known.contains($0.id) }
                    if !added.isEmpty {
                        summary.newOptions += added.count
                        if let journal {
                            journal.willEdit(existing)
                            existing.options = existing.options + added
                        }
                    }
                    targets[f.id] = (existing.type, existing)
                } else if targets[f.id] == nil {
                    summary.newFields += 1
                    let type = FieldType(rawValue: f.type)!   // validated
                    let sort = usedFieldSorts.contains(f.sortIndex) ? (usedFieldSorts.max() ?? -1) + 1 : f.sortIndex
                    usedFieldSorts.insert(sort)
                    var model: FieldDefinition?
                    if let journal, let project {
                        let field = FieldDefinition()
                        field.id = f.id
                        field.name = f.name
                        field.type = type
                        field.isRequired = f.isRequired
                        field.isDisabled = f.isDisabled
                        field.sortIndex = sort
                        field.unit = f.unit
                        field.decimals = f.decimals
                        field.ratingMax = f.ratingMax
                        field.options = f.options
                        context.insert(field)
                        journal.inserted(field)
                        field.project = project
                        model = field
                    }
                    targets[f.id] = (type, model)
                }
            }

            for e in p.entries {
                var entry: Entry?
                var filled: Set<UUID> = []
                if knownEntryIDs.contains(e.id) {
                    if let existing = entries[e.id], existing.project?.id != p.id {
                        summary.skippedValues += e.values.filter { !valueIDs.contains($0.id) }.count
                        continue
                    }
                    summary.existingEntries += 1
                    entry = entries[e.id]
                    filled = Set((entry?.values ?? []).compactMap { $0.field?.id })
                } else {
                    summary.newEntries += 1
                    knownEntryIDs.insert(e.id)
                    if let journal, let project {
                        let model = Entry()
                        model.id = e.id
                        model.dayKey = ExportDates.parseDay(e.date)!.key
                        model.occurredAt = e.time.flatMap(ExportDates.parseTimestamp)
                        model.createdAt = ExportDates.parseTimestamp(e.createdAt)!
                        context.insert(model)
                        journal.inserted(model)
                        model.project = project
                        entries[e.id] = model
                        entry = model
                    }
                }
                for v in e.values where !valueIDs.contains(v.id) {
                    guard let target = targets[v.fieldId], Self.fits(v.value, target.type), !filled.contains(v.fieldId) else {
                        summary.skippedValues += 1
                        continue
                    }
                    filled.insert(v.fieldId)
                    valueIDs.insert(v.id)
                    summary.newValues += 1
                    if let journal, let entry, let field = target.model {
                        let value = FieldValue()
                        value.id = v.id
                        context.insert(value)
                        journal.inserted(value)
                        value.entry = entry
                        value.field = field
                        switch v.value {
                        case .number(let n): value.number = n
                        case .bool(let b): value.bool = b
                        case .text(let s): value.text = s
                        case .options(let ids): value.optionIDs = ids
                        }
                    }
                }
            }
        }
        return summary
    }

    /// Everything the merge force-unwraps, checked before anything is written.
    private func validate(_ document: ExportDocument) throws {
        for p in document.projects {
            guard ExportDates.parseTimestamp(p.createdAt) != nil else { throw ImportError.invalidData("project \(p.id): createdAt") }
            for f in p.fields where FieldType(rawValue: f.type) == nil {
                throw ImportError.invalidData("field \(f.id): unknown type \(f.type)")
            }
            for e in p.entries {
                guard ExportDates.parseDay(e.date) != nil, ExportDates.parseTimestamp(e.createdAt) != nil,
                      e.time.map({ ExportDates.parseTimestamp($0) != nil }) ?? true else {
                    throw ImportError.invalidData("entry \(e.id): date or time")
                }
            }
        }
    }

    private static func fits(_ value: ExportScalar, _ type: FieldType) -> Bool {
        switch (value, type) {
        case (.number(let n), .number), (.number(let n), .count), (.number(let n), .rating), (.number(let n), .duration):
            return n.isFinite
        case (.bool, .boolean), (.text, .text):
            return true
        case (.options(let ids), .scale), (.options(let ids), .singleChoice), (.options(let ids), .multiTag):
            return !ids.isEmpty
        default:
            return false
        }
    }
}
