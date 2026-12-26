import Foundation
import SwiftData

/// Writes imports into the store. Every import is ONE save: if the store refuses it, the journal
/// undoes everything the import put in the context (see `WriteJournal`), so the store and every
/// object a screen holds are exactly as before.
///
/// A Since export merges by UUID: a project, field, option, entry or value whose id is already in
/// the store is left as it is (never overwritten); everything else is added.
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

    /// Where a value of the file may go: the field's type, the field (when writing) and its option ids.
    private struct FieldTarget {
        var type: FieldType
        var model: FieldDefinition?
        var optionIDs: Set<UUID>
        var ratingMax: Int
    }

    /// Counts (journal nil) or performs (journal set) the merge. Both take exactly the same
    /// decisions, so a summary always matches the import that follows it.
    ///
    /// A malformed file cannot plant one UUID twice: a field or entry id seen earlier in the file
    /// is skipped (and counted), and so is an option id that belongs to another field here or
    /// earlier in the file. A field of a type this app does not know is skipped with its values.
    private func merge(_ document: ExportDocument, journal: WriteJournal?) throws -> SinceImportSummary {
        try validate(document)
        var summary = SinceImportSummary()
        var projects = Dictionary(try context.fetch(FetchDescriptor<Project>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let storedFields = Dictionary(
            try context.fetch(FetchDescriptor<FieldDefinition>()).filter { $0.project != nil }.map { ($0.id, $0) },
            uniquingKeysWith: { a, _ in a })
        let storedEntries = Dictionary(try context.fetch(FetchDescriptor<Entry>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var valueIDs = Set(try context.fetch(FetchDescriptor<FieldValue>()).map(\.id))
        var optionOwners: [UUID: UUID] = [:]
        for field in storedFields.values {
            for option in field.options where optionOwners[option.id] == nil { optionOwners[option.id] = field.id }
        }
        var seenProjectIDs = Set(projects.keys)
        var seenFieldIDs = Set<UUID>()
        var seenEntryIDs = Set<UUID>()
        var repair = Self.mayHoldOldDays(document) ? DayKeyRepair() : nil
        var usedSorts = Set(projects.values.map(\.sortIndex))

        for p in document.projects {
            var project = projects[p.id]
            if seenProjectIDs.contains(p.id) {
                summary.existingProjects += 1
            } else {
                summary.newProjects += 1
                seenProjectIDs.insert(p.id)
                let sort = usedSorts.contains(p.sortIndex) ? (usedSorts.max() ?? -1) + 1 : p.sortIndex
                usedSorts.insert(sort)
                if let journal {
                    let model = Project()
                    model.id = p.id
                    model.name = p.name
                    model.colorIndex = p.colorIndex
                    model.sortIndex = sort
                    model.tracksTime = p.tracksTime
                    model.predictsNext = p.predictsNext
                    model.remindsWhenOverdue = p.remindsWhenOverdue
                    model.isArchived = p.isArchived
                    model.createdAt = ExportDates.parseTimestamp(p.createdAt)!
                    context.insert(model)
                    journal.inserted(model)
                    projects[p.id] = model
                    project = model
                }
            }

            var targets: [UUID: FieldTarget] = [:]
            var usedFieldSorts = Set((project?.fields ?? []).map(\.sortIndex))
            for f in p.fields {
                guard seenFieldIDs.insert(f.id).inserted, let type = FieldType(rawValue: f.type) else {
                    summary.skippedFields += 1
                    continue
                }
                if let existing = storedFields[f.id] {
                    guard existing.project?.id == p.id else {
                        summary.skippedFields += 1
                        continue
                    }
                    let added = Self.claim(f.options, for: f.id, owners: &optionOwners, summary: &summary)
                    if !added.isEmpty {
                        summary.newOptions += added.count
                        if let journal {
                            journal.willEdit(existing)
                            existing.options = existing.options + added
                        }
                    }
                    targets[f.id] = FieldTarget(type: existing.type, model: existing,
                                                optionIDs: Set(existing.options.map(\.id) + added.map(\.id)),
                                                ratingMax: existing.ratingMax)
                } else {
                    summary.newFields += 1
                    let options = Self.claim(f.options, for: f.id, owners: &optionOwners, summary: &summary)
                    // The editor's rules, whatever the file says: a rating out of 5 or 10, 0 to 3 decimals.
                    let ratingMax = f.ratingMax >= 10 ? 10 : 5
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
                        field.decimals = min(max(f.decimals, 0), 3)
                        field.ratingMax = ratingMax
                        field.options = options
                        context.insert(field)
                        journal.inserted(field)
                        field.project = project
                        model = field
                    }
                    targets[f.id] = FieldTarget(type: type, model: model, optionIDs: Set(options.map(\.id)), ratingMax: ratingMax)
                }
            }

            for e in p.entries {
                guard seenEntryIDs.insert(e.id).inserted else {
                    summary.skippedEntries += 1
                    continue
                }
                var entry: Entry?
                var filled: Set<UUID> = []
                if let existing = storedEntries[e.id] {
                    guard existing.project?.id == p.id else {
                        summary.skippedEntries += 1
                        continue
                    }
                    summary.existingEntries += 1
                    entry = existing
                    filled = Set((existing.values ?? []).compactMap { $0.field?.id })
                } else {
                    summary.newEntries += 1
                    if let journal, let project {
                        let model = Entry()
                        model.id = e.id
                        model.occurredAt = e.time.flatMap(ExportDates.parseTimestamp)
                        model.createdAt = ExportDates.parseTimestamp(e.createdAt)!
                        model.dayKey = Self.day(of: e, at: model.occurredAt, made: model.createdAt, repair: &repair).key
                        context.insert(model)
                        journal.inserted(model)
                        model.project = project
                        entry = model
                    }
                }
                for v in e.values where !valueIDs.contains(v.id) {
                    guard let target = targets[v.fieldId], Self.fits(v.value, target), !filled.contains(v.fieldId) else {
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
                        case .options(let ids): value.optionIDs = Self.unique(ids)
                        }
                    }
                }
            }
        }
        return summary
    }

    /// Exports of 0.7 and later hold right days only: nothing in them is second-guessed.
    private static func mayHoldOldDays(_ document: ExportDocument) -> Bool {
        guard let version = document.appVersion?.split(separator: " ").first else { return true }
        return String(version).compare("0.7", options: .numeric) == .orderedAscending
    }

    /// The entry's day. Versions before 0.7 could export a day in the device's own calendar, or
    /// 1970-01-01 for one that does not exist in the Gregorian calendar: see `DayKeyRepair`.
    private static func day(of entry: ExportEntry, at time: Date?, made: Date, repair: inout DayKeyRepair?) -> LocalDay {
        let day = ExportDates.parseDay(entry.date)!
        guard repair != nil else { return day }
        if entry.date == "1970-01-01", let time = entry.time, let written = ExportDates.parseDay(String(time.prefix(10))),
           abs(written.days(until: day)) > 1 { return written }
        return repair?.day(for: day.key, occurredAt: time, createdAt: made) ?? day
    }

    /// The options of `options` that are new to the field `fieldID`, which it now owns. An option
    /// another field already owns is skipped and counted; one the field already has is left out.
    private static func claim(
        _ options: [FieldOption], for fieldID: UUID, owners: inout [UUID: UUID], summary: inout SinceImportSummary
    ) -> [FieldOption] {
        var claimed: [FieldOption] = []
        for option in options {
            switch owners[option.id] {
            case nil:
                owners[option.id] = fieldID
                claimed.append(option)
            case fieldID?:
                continue
            default:
                summary.skippedOptions += 1
            }
        }
        return claimed
    }

    /// Everything the merge force-unwraps, checked before anything is written.
    private func validate(_ document: ExportDocument) throws {
        for p in document.projects {
            guard ExportDates.parseTimestamp(p.createdAt) != nil else { throw ImportError.invalidData("project \(p.id): createdAt") }
            for e in p.entries {
                guard ExportDates.parseDay(e.date) != nil, ExportDates.parseTimestamp(e.createdAt) != nil,
                      e.time.map({ ExportDates.parseTimestamp($0) != nil }) ?? true else {
                    throw ImportError.invalidData("entry \(e.id): date or time")
                }
            }
        }
    }

    /// The value is of the field's kind, and every option it names is one of that field's.
    /// Numbers follow `FieldValueRange`, the rule every write uses.
    private static func fits(_ value: ExportScalar, _ target: FieldTarget) -> Bool {
        switch (value, target.type) {
        case (.number(let n), .number), (.number(let n), .count), (.number(let n), .rating), (.number(let n), .duration):
            return FieldValueRange.accepts(n, type: target.type, ratingMax: target.ratingMax)
        case (.bool, .boolean), (.text, .text):
            return true
        case (.options(let ids), .scale), (.options(let ids), .singleChoice):
            // One level or one choice, as the app stores it.
            return ids.count == 1 && target.optionIDs.contains(ids[0])
        case (.options(let ids), .multiTag):
            return !ids.isEmpty && ids.allSatisfy(target.optionIDs.contains)
        default:
            return false
        }
    }

    /// `ids` in order, each once.
    private static func unique(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }
}
