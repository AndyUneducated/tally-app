import Foundation
import SwiftData

public enum EntryServiceError: Error, Equatable {
    case typeMismatch
    case missingRequired([UUID])
    /// An hour outside 0...23 or a minute outside 0...59.
    case invalidTime
    /// A number outside `FieldValueRange` for its field.
    case valueOutOfRange
}

/// What a one-tap log from outside the app (Siri, the widget) did.
public enum QuickLogOutcome: Equatable {
    case logged(Entry)
    /// The project has required fields: nothing was logged; the app must collect them.
    case needsDetails(projectName: String)
    /// No such project, or it is archived: nothing was logged.
    case projectNotFound
}

@MainActor
public struct EntryService {
    let context: ModelContext
    private let save: (ModelContext) throws -> Void

    public init(context: ModelContext) {
        self.context = context
        save = { try $0.save() }
    }

    #if DEBUG
    /// Tests only (not in release builds): `save` stands in for `ModelContext.save()` (of this
    /// context, or of the short-lived one a deletion goes through) so a refused save can be simulated.
    @_spi(Testing)
    public init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) {
        self.context = context
        self.save = save
    }
    #endif

    /// Instant logging: day = today, occurredAt = now. Required fields are not checked here
    /// (the UI collects them first).
    @discardableResult
    public func logNow(_ project: Project, now: Date = .now, calendar: Calendar = .current) throws -> Entry {
        let journal = WriteJournal()
        let entry = makeEntry(in: project, day: LocalDay(date: now, calendar: calendar), occurredAt: now, journal: journal)
        try commit(journal)
        return entry
    }

    /// One tap from Siri or the widget: logs now only when the project exists, is not archived and
    /// has no enabled required field. Otherwise nothing is written.
    public func quickLog(projectID: UUID, now: Date = .now, calendar: Calendar = .current) throws -> QuickLogOutcome {
        let match = try context.fetch(FetchDescriptor<Project>(
            predicate: #Predicate { $0.id == projectID && !$0.isArchived }))
        guard let project = match.first else { return .projectNotFound }
        guard requiredFields(of: project).isEmpty else { return .needsDetails(projectName: project.name) }
        return .logged(try logNow(project, now: now, calendar: calendar))
    }

    /// The project a widget's log link (`LogLink`) should ask required fields for: it must exist,
    /// be active and still have an enabled required field. nil means the link does nothing.
    public func requiredFieldsTarget(for url: URL) throws -> Project? {
        guard let id = LogLink.projectID(from: url) else { return nil }
        let match = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id && !$0.isArchived }))
        guard let project = match.first, !requiredFields(of: project).isEmpty else { return nil }
        return project
    }

    /// Back-fill: no time of day.
    @discardableResult
    public func logPast(_ project: Project, on day: LocalDay) throws -> Entry {
        let journal = WriteJournal()
        let entry = makeEntry(in: project, day: day, occurredAt: nil, journal: journal)
        try commit(journal)
        return entry
    }

    /// Creates an entry with initial values. Throws `missingRequired` (and creates nothing) when an
    /// enabled required field has no value; throws `typeMismatch` or
    /// `valueOutOfRange` (and creates nothing) on a bad input.
    /// A nil `day` means "now": today in `calendar`, with `occurredAt = now`.
    @discardableResult
    public func log(
        _ project: Project, on day: LocalDay?, values: [UUID: FieldInput],
        now: Date = .now, calendar: Calendar = .current
    ) throws -> Entry {
        let fields = (project.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        var normalized: [(FieldDefinition, FieldInput)] = []
        for field in fields {
            guard let raw = values[field.id], let input = try Self.normalized(raw, for: field) else { continue }
            normalized.append((field, input))
        }
        let provided = Set(normalized.map { $0.0.id })
        let missing = requiredFields(of: project).map(\.id).filter { !provided.contains($0) }
        guard missing.isEmpty else { throw EntryServiceError.missingRequired(missing) }

        let journal = WriteJournal()
        let entry = makeEntry(
            in: project,
            day: day ?? LocalDay(date: now, calendar: calendar),
            occurredAt: day == nil ? now : nil,
            journal: journal)
        for (field, input) in normalized {
            insertValue(input, for: field, in: entry, journal: journal)
        }
        try commit(journal)
        return entry
    }

    /// Shared by undo and delete.
    public func delete(_ entry: Entry) throws {
        try context.deleteThroughStore(entry, save: save)
    }

    /// nil, blank text and empty options all mean "unset" and remove the FieldValue row.
    public func setValue(_ input: FieldInput?, for field: FieldDefinition, in entry: Entry) throws {
        let normalized = try input.flatMap { try Self.normalized($0, for: field) }
        let existing = (entry.values ?? []).first { $0.field?.id == field.id }
        guard let normalized else {
            if let existing { try context.deleteThroughStore(existing, save: save) }
            return
        }
        let journal = WriteJournal()
        if let existing {
            journal.willEdit(existing)
            apply(normalized, to: existing)
        } else {
            insertValue(normalized, for: field, in: entry, journal: journal)
        }
        try commit(journal)
    }

    public func input(for field: FieldDefinition, in entry: Entry) -> FieldInput? {
        (entry.values ?? []).first { $0.field?.id == field.id }?.input(for: field.type)
    }

    public func missingRequiredFields(in entry: Entry) -> [FieldDefinition] {
        guard let project = entry.project else { return [] }
        return requiredFields(of: project).filter { input(for: $0, in: entry) == nil }
    }

    /// Enabled and required fields, by `sortIndex`.
    public func requiredFields(of project: Project) -> [FieldDefinition] {
        (project.fields ?? [])
            .filter { $0.isRequired && !$0.isDisabled }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// The field the required-fields sheet focuses on opening: the first required field, when it
    /// is typed into (number or text). nil means no keyboard at first.
    public func autofocusField(of project: Project) -> FieldDefinition? {
        guard let first = requiredFields(of: project).first, first.type.takesKeyboardInput else { return nil }
        return first
    }

    /// Moves the entry to another day. An entry with a time of day keeps its hour and minute on
    /// the new day (`keepingTime`, the default), whatever the Precise time switch says: turning a
    /// switch off deletes nothing. A back-filled entry without a time stays without one. Day and
    /// time are written in one save, so a refused save leaves both as they were.
    public func move(_ entry: Entry, to day: LocalDay, keepingTime: Bool = true, calendar: Calendar = .current) throws {
        var time: Date?
        if keepingTime, let old = entry.occurredAt {
            let parts = calendar.dateComponents([.hour, .minute], from: old)
            time = try Self.instant(on: day, hour: parts.hour ?? 0, minute: parts.minute ?? 0, calendar: calendar)
        }
        let journal = WriteJournal()
        journal.willEdit(entry)
        entry.dayKey = day.key
        entry.occurredAt = time
        try commit(journal)
    }

    /// `repairDayKeys`: new days for entries, in one save. A time that was not on the new day (nor
    /// next to it, as in another time zone) moves there with its hour and minute.
    func rewrite(_ fixes: [(entry: Entry, day: LocalDay)], calendar: Calendar) throws {
        let journal = WriteJournal()
        for (entry, day) in fixes {
            journal.willEdit(entry)
            entry.dayKey = day.key
            guard let old = entry.occurredAt, abs(LocalDay(date: old, calendar: calendar).days(until: day)) > 1 else { continue }
            let parts = calendar.dateComponents([.hour, .minute], from: old)
            entry.occurredAt = try? Self.instant(on: day, hour: parts.hour ?? 0, minute: parts.minute ?? 0, calendar: calendar)
        }
        try commit(journal)
    }

    /// Precise time (spec 7.2): the entry happened at `hour`:`minute` of its own day in
    /// `calendar`'s time zone. The day key never changes; a time that daylight saving skips
    /// becomes the next valid time of that day.
    public func setTime(of entry: Entry, hour: Int, minute: Int, calendar: Calendar = .current) throws {
        let date = try Self.instant(on: entry.day, hour: hour, minute: minute, calendar: calendar)
        let journal = WriteJournal()
        journal.willEdit(entry)
        entry.occurredAt = date
        try commit(journal)
    }

    /// `hour`:`minute` on `day` in `calendar`'s time zone, never on another day.
    private static func instant(on day: LocalDay, hour: Int, minute: Int, calendar: Calendar) throws -> Date {
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { throw EntryServiceError.invalidTime }
        guard var date = day.date(hour: hour, minute: minute, calendar: calendar) else { throw EntryServiceError.invalidTime }
        // Never let a skipped hour spill the instant into another day.
        if LocalDay(date: date, calendar: calendar) != day, let noon = day.date(calendar: calendar) {
            date = noon
        }
        return date
    }

    // MARK: - Private


    /// Saves, or on failure undoes exactly this write (see `WriteJournal`) and throws, so nothing
    /// stays pending, a retry cannot write the same change twice, and every object a screen holds
    /// stays readable.
    private func commit(_ journal: WriteJournal) throws {
        do {
            try save(context)
        } catch {
            journal.undo(in: context)
            throw error
        }
    }

    private func makeEntry(in project: Project, day: LocalDay, occurredAt: Date?, journal: WriteJournal) -> Entry {
        let entry = Entry()
        entry.dayKey = day.key
        entry.occurredAt = occurredAt
        context.insert(entry)
        journal.inserted(entry)
        entry.project = project
        return entry
    }

    private func insertValue(_ input: FieldInput, for field: FieldDefinition, in entry: Entry, journal: WriteJournal) {
        let value = FieldValue()
        context.insert(value)
        journal.inserted(value)
        value.entry = entry
        value.field = field
        apply(input, to: value)
    }

    private func apply(_ input: FieldInput, to value: FieldValue) {
        value.number = nil; value.bool = nil; value.text = nil; value.optionIDs = []
        switch input {
        case .number(let n): value.number = n
        case .bool(let b): value.bool = b
        case .text(let s): value.text = s
        case .options(let ids): value.optionIDs = ids
        }
    }

    /// Checks the input matches the field type and returns it in stored form; nil means "unset".
    private static func normalized(_ input: FieldInput, for field: FieldDefinition) throws -> FieldInput? {
        switch (input, field.type) {
        case (.number(let n), .number), (.number(let n), .count), (.number(let n), .rating), (.number(let n), .duration):
            guard FieldValueRange.accepts(n, type: field.type, ratingMax: field.ratingMax) else {
                throw EntryServiceError.valueOutOfRange
            }
            return input
        case (.bool, .boolean):
            return input
        case (.text(let s), .text):
            return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : input
        case (.options(let ids), .scale), (.options(let ids), .singleChoice):
            return ids.first.map { .options([$0]) }
        case (.options(let ids), .multiTag):
            return ids.isEmpty ? nil : input
        default:
            throw EntryServiceError.typeMismatch
        }
    }
}
