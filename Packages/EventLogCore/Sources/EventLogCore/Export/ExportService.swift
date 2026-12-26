import Foundation
import SwiftData

/// What an export covers.
public enum ExportScope {
    /// Every project, archived ones included.
    case all
    case project(Project)
    /// For an export on another context than the one the project was read in.
    case projectID(UUID)
}

/// Reads the store into an `ExportDocument`. Only reads; never writes. It uses its context wherever
/// that lives, so a big export runs on a background context.
public struct ExportService {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func document(
        of scope: ExportScope, exportedAt: Date = .now, timeZone: TimeZone = .current, appVersion: String? = nil
    ) throws -> ExportDocument {
        let projects: [Project]
        switch scope {
        case .all:
            projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))
        case .project(let project):
            projects = [project]
        case .projectID(let id):
            projects = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id }))
        }
        return ExportDocument(
            exportedAt: ExportDates.timestamp(exportedAt, in: timeZone),
            appVersion: appVersion,
            timeZone: timeZone.identifier,
            projects: projects.map { Self.export($0, timeZone: timeZone) })
    }

    /// The archive to share and its file name (`Tally-export-2026-11-30.zip`, or
    /// `Tally-<project>-2026-11-30.zip` for one project).
    public func archive(
        of scope: ExportScope, now: Date = .now, timeZone: TimeZone = .current, appVersion: String? = nil
    ) throws -> (fileName: String, data: Data) {
        let document = try document(of: scope, exportedAt: now, timeZone: timeZone, appVersion: appVersion)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = LocalDay(date: now, calendar: calendar)
        let name: String?
        if case .all = scope { name = nil } else { name = document.projects.first?.name }
        return (ExportPackage.fileName(projectName: name, on: day),
                try ExportPackage.archive(for: document, modified: now, calendar: calendar))
    }

    // MARK: - Private

    private static func export(_ project: Project, timeZone: TimeZone) -> ExportProject {
        let fields = (project.fields ?? []).sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
        let fieldOrder = Dictionary(fields.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = (project.entries ?? []).sorted(by: entryOrder)
        return ExportProject(
            id: project.id, name: project.name, colorIndex: project.colorIndex,
            sortIndex: project.sortIndex, tracksTime: project.tracksTime, predictsNext: project.predictsNext,
            remindsWhenOverdue: project.remindsWhenOverdue, isArchived: project.isArchived,
            createdAt: ExportDates.timestamp(project.createdAt, in: timeZone),
            fields: fields.map { field in
                ExportField(
                    id: field.id, name: field.name, type: field.typeRaw, isRequired: field.isRequired,
                    isDisabled: field.isDisabled, sortIndex: field.sortIndex, unit: field.unit,
                    decimals: field.decimals, ratingMax: field.ratingMax, options: field.options)
            },
            entries: entries.map { entry in
                let values = (entry.values ?? [])
                    .compactMap { value -> (Int, ExportValue)? in
                        guard let field = value.field, let order = fieldOrder[field.id],
                              let exported = export(value, of: field) else { return nil }
                        return (order, exported)
                    }
                    .sorted { $0.0 < $1.0 }
                    .map(\.1)
                return ExportEntry(
                    id: entry.id, date: ExportDates.day(entry.day),
                    time: entry.occurredAt.map { ExportDates.timestamp($0, in: timeZone) },
                    createdAt: ExportDates.timestamp(entry.createdAt, in: timeZone), values: values)
            })
    }

    /// Oldest first: by day, then time of day (entries without one by when they were made).
    static func entryOrder(_ a: Entry, _ b: Entry) -> Bool {
        (a.dayKey, a.occurredAt ?? a.createdAt, a.createdAt) < (b.dayKey, b.occurredAt ?? b.createdAt, b.createdAt)
    }

    /// nil when the value holds nothing for its field's type (unset).
    private static func export(_ value: FieldValue, of field: FieldDefinition) -> ExportValue? {
        let scalar: ExportScalar
        var labels: [String]?
        switch field.type {
        case .number, .count, .rating, .duration:
            guard let number = value.number, number.isFinite else { return nil }
            scalar = .number(number)
        case .boolean:
            guard let bool = value.bool else { return nil }
            scalar = .bool(bool)
        case .text:
            guard let text = value.text else { return nil }
            scalar = .text(text)
        case .scale, .singleChoice, .multiTag:
            guard !value.optionIDs.isEmpty else { return nil }
            scalar = .options(value.optionIDs)
            let byID = Dictionary(field.options.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
            labels = value.optionIDs.compactMap { byID[$0] }
        }
        return ExportValue(id: value.id, fieldId: field.id, value: scalar, labels: labels)
    }
}
