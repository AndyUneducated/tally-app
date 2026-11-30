import Foundation

/// A field as plain values, for statistics computed away from the live models.
public struct StatsField: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var type: FieldType
    public var isDisabled: Bool
    public var sortIndex: Int
    public var unit: String?
    public var decimals: Int
    public var ratingMax: Int
    /// In level order for a scale. Removed options stay, so history keeps its labels.
    public var options: [FieldOption]

    public init(
        id: UUID, name: String, type: FieldType, isDisabled: Bool, sortIndex: Int, unit: String?, decimals: Int,
        ratingMax: Int, options: [FieldOption]
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.isDisabled = isDisabled
        self.sortIndex = sortIndex
        self.unit = unit
        self.decimals = decimals
        self.ratingMax = ratingMax
        self.options = options
    }

    @MainActor
    public init(_ field: FieldDefinition) {
        self.init(id: field.id, name: field.name, type: field.type, isDisabled: field.isDisabled,
                  sortIndex: field.sortIndex, unit: field.unit, decimals: field.decimals,
                  ratingMax: field.ratingMax, options: field.options)
    }
}

/// One set value. Unset values are absent, never zero or empty (spec 5.3).
public enum StatsValue: Sendable, Equatable {
    case number(Double)
    case bool(Bool)
    case text(String)
    case options([UUID])
}

public struct StatsEntry: Sendable, Equatable {
    public var day: LocalDay
    /// Hour of day (0–23) of `occurredAt` on the reader's clock; nil for back-filled entries.
    public var hour: Int?
    /// Keyed by field id; only set values.
    public var values: [UUID: StatsValue]

    public init(day: LocalDay, hour: Int?, values: [UUID: StatsValue]) {
        self.day = day
        self.hour = hour
        self.values = values
    }
}

/// Everything the statistics read from a project, copied once on the main actor so the
/// computation can run anywhere.
public struct StatisticsSnapshot: Sendable {
    public var tracksTime: Bool
    public var fields: [StatsField]
    public var entries: [StatsEntry]

    public init(tracksTime: Bool, fields: [StatsField], entries: [StatsEntry]) {
        self.tracksTime = tracksTime
        self.fields = fields
        self.entries = entries
    }

    /// - Parameter calendar: only the hour of day uses it; days come from the stored day keys.
    @MainActor
    public init(project: Project, calendar: Calendar = .current) {
        let fields = (project.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        let types = Dictionary(fields.map { ($0.id, $0.type) }, uniquingKeysWith: { first, _ in first })
        let entries = (project.entries ?? []).map { entry -> StatsEntry in
            var values: [UUID: StatsValue] = [:]
            for value in entry.values ?? [] {
                guard let id = value.field?.id, let type = types[id], let converted = Self.convert(value, type: type)
                else { continue }
                values[id] = converted
            }
            let hour = entry.occurredAt.map { calendar.component(.hour, from: $0) }
            return StatsEntry(day: entry.day, hour: hour, values: values)
        }
        self.init(tracksTime: project.tracksTime, fields: fields.map(StatsField.init), entries: entries)
    }

    @MainActor
    private static func convert(_ value: FieldValue, type: FieldType) -> StatsValue? {
        switch type {
        case .number, .count, .rating, .duration:
            return value.number.flatMap { $0.isFinite ? .number($0) : nil }
        case .boolean:
            return value.bool.map(StatsValue.bool)
        case .text:
            guard let text = value.text, !text.isEmpty else { return nil }
            return .text(text)
        case .scale, .singleChoice, .multiTag:
            return value.optionIDs.isEmpty ? nil : .options(value.optionIDs)
        }
    }
}
