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

    /// The largest duration statistics accept: 10 million minutes (about 19 years).
    public static let maxDurationMinutes = 1e7

    /// Whether a number can be a value of this field: a rating is a whole number from 1 to its
    /// maximum, a duration 0 ... `maxDurationMinutes` minutes, a count a whole number from 0, any
    /// number finite. Values that fail are left out of the statistics (imports and old builds
    /// could store them).
    public func accepts(_ n: Double) -> Bool {
        guard n.isFinite else { return false }
        switch type {
        case .rating: return n == n.rounded() && n >= 1 && n <= Double(ratingMax)
        case .duration: return n >= 0 && n <= Self.maxDurationMinutes
        case .count: return n == n.rounded() && n >= 0 && n <= StatisticsText.limit
        default: return abs(n) <= StatisticsText.limit
        }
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
        let fields = (project.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }.map(StatsField.init)
        let byID = Dictionary(fields.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = (project.entries ?? []).map { entry -> StatsEntry in
            var values: [UUID: StatsValue] = [:]
            // Two values for one field (never written by the app, but possible in a store) resolve
            // the same way every time: the greatest value id wins.
            var chosen: [UUID: String] = [:]
            for value in entry.values ?? [] {
                guard let id = value.field?.id, let field = byID[id], let converted = Self.convert(value, field: field)
                else { continue }
                let key = value.id.uuidString
                if let previous = chosen[id], previous > key { continue }
                chosen[id] = key
                values[id] = converted
            }
            let hour = entry.occurredAt.map { calendar.component(.hour, from: $0) }
            return StatsEntry(day: entry.day, hour: hour, values: values)
        }
        self.init(tracksTime: project.tracksTime, fields: fields, entries: entries)
    }

    @MainActor
    private static func convert(_ value: FieldValue, field: StatsField) -> StatsValue? {
        switch field.type {
        case .number, .count, .rating, .duration:
            return value.number.flatMap { field.accepts($0) ? .number($0) : nil }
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
