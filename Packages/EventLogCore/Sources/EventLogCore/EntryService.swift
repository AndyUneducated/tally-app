import Foundation
import SwiftData

public enum EntryServiceError: Error, Equatable {
    case typeMismatch
    case missingRequired([UUID])
}

@MainActor
public struct EntryService {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// Instant logging: day = today, occurredAt = now. Required fields are not checked here
    /// (the UI collects them first).
    @discardableResult
    public func logNow(_ project: Project, now: Date = .now, calendar: Calendar = .current) throws -> Entry {
        let entry = makeEntry(in: project, day: LocalDay(date: now, calendar: calendar), occurredAt: now)
        try context.save()
        return entry
    }

    /// Back-fill: no time of day.
    @discardableResult
    public func logPast(_ project: Project, on day: LocalDay) throws -> Entry {
        let entry = makeEntry(in: project, day: day, occurredAt: nil)
        try context.save()
        return entry
    }

    /// Creates an entry with initial values. Throws `missingRequired` (and creates nothing) when an
    /// enabled required field has no value; throws `typeMismatch` (and creates nothing) on a bad input.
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

        let entry = makeEntry(
            in: project,
            day: day ?? LocalDay(date: now, calendar: calendar),
            occurredAt: day == nil ? now : nil)
        for (field, input) in normalized {
            insertValue(input, for: field, in: entry)
        }
        try context.save()
        return entry
    }

    /// Shared by undo and delete.
    public func delete(_ entry: Entry) throws {
        context.delete(entry)
        try context.save()
    }

    /// nil, blank text and empty options all mean "unset" and remove the FieldValue row.
    public func setValue(_ input: FieldInput?, for field: FieldDefinition, in entry: Entry) throws {
        let normalized = try input.flatMap { try Self.normalized($0, for: field) }
        let existing = (entry.values ?? []).first { $0.field?.id == field.id }
        guard let normalized else {
            if let existing { context.delete(existing) }
            try context.save()
            return
        }
        if let existing {
            apply(normalized, to: existing)
        } else {
            insertValue(normalized, for: field, in: entry)
        }
        try context.save()
    }

    public func input(for field: FieldDefinition, in entry: Entry) -> FieldInput? {
        guard let value = (entry.values ?? []).first(where: { $0.field?.id == field.id }) else { return nil }
        switch field.type {
        case .number, .count, .rating, .duration: return value.number.map(FieldInput.number)
        case .boolean: return value.bool.map(FieldInput.bool)
        case .text: return value.text.map(FieldInput.text)
        case .scale, .singleChoice, .multiTag: return .options(value.optionIDs)
        }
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

    /// Changes the day; the time of day no longer applies.
    public func move(_ entry: Entry, to day: LocalDay) throws {
        entry.dayKey = day.key
        entry.occurredAt = nil
        try context.save()
    }

    // MARK: - Private

    private func makeEntry(in project: Project, day: LocalDay, occurredAt: Date?) -> Entry {
        let entry = Entry()
        entry.dayKey = day.key
        entry.occurredAt = occurredAt
        context.insert(entry)
        entry.project = project
        return entry
    }

    private func insertValue(_ input: FieldInput, for field: FieldDefinition, in entry: Entry) {
        let value = FieldValue()
        context.insert(value)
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
        case (.number, .number), (.number, .count), (.number, .rating), (.number, .duration):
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
