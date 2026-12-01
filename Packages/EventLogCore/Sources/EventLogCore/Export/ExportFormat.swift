import Foundation

/// `data.json`: everything needed to restore the exported projects exactly. Keys and type names are
/// English whatever the interface language; user text is verbatim. An optional attribute that is
/// not set is absent, and so is a field value nobody filled in. `schema.json` describes it.
///
/// Versioning: `formatVersion` is "major.minor". A reader accepts any minor version of a major
/// version it knows (minor versions only add optional keys) and rejects other majors.
/// 1.1 added `predictsNext` and `remindsWhenOverdue` to projects (absent in 1.0: both off).
/// Files from app versions before 0.6.3 may carry a project `symbolName` (an icon that is no
/// longer used); it is ignored.
public struct ExportDocument: Codable, Equatable, Sendable {
    public static let formatName = "since-export"
    public static let currentVersion = "1.1"
    public static let supportedMajorVersion = 1

    public var format: String = ExportDocument.formatName
    public var formatVersion: String = ExportDocument.currentVersion
    /// ISO 8601 with offset.
    public var exportedAt: String
    /// "0.2.0 (3)": the app's version and build.
    public var appVersion: String?
    /// The time zone the timestamps were written in (an IANA name).
    public var timeZone: String?
    public var projects: [ExportProject]
}

public struct ExportProject: Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var colorIndex: Int
    public var sortIndex: Int
    public var tracksTime: Bool
    /// Since 1.1; read as false when absent.
    public var predictsNext: Bool = false
    /// Since 1.1; read as false when absent.
    public var remindsWhenOverdue: Bool = false
    public var isArchived: Bool
    public var createdAt: String
    public var fields: [ExportField]
    public var entries: [ExportEntry]
}

extension ExportProject {
    /// Accepts 1.0 projects, which have no advanced options.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        colorIndex = try c.decode(Int.self, forKey: .colorIndex)
        sortIndex = try c.decode(Int.self, forKey: .sortIndex)
        tracksTime = try c.decode(Bool.self, forKey: .tracksTime)
        predictsNext = try c.decodeIfPresent(Bool.self, forKey: .predictsNext) ?? false
        remindsWhenOverdue = try c.decodeIfPresent(Bool.self, forKey: .remindsWhenOverdue) ?? false
        isArchived = try c.decode(Bool.self, forKey: .isArchived)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        fields = try c.decode([ExportField].self, forKey: .fields)
        entries = try c.decode([ExportEntry].self, forKey: .entries)
    }
}

public struct ExportField: Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// A `FieldType` raw value.
    public var type: String
    public var isRequired: Bool
    public var isDisabled: Bool
    public var sortIndex: Int
    public var unit: String?
    public var decimals: Int
    public var ratingMax: Int
    /// In order; for `scale` the order is the level (first = lowest).
    public var options: [FieldOption]
}

public struct ExportEntry: Codable, Equatable, Sendable {
    public var id: UUID
    /// `YYYY-MM-DD`, the local calendar day.
    public var date: String
    /// ISO 8601 with offset; absent for an entry back-filled without a time.
    public var time: String?
    public var createdAt: String
    public var values: [ExportValue]
}

public struct ExportValue: Codable, Equatable, Sendable {
    public var id: UUID
    public var fieldId: UUID
    public var value: ExportScalar
    /// The labels of `value`'s options, for readers; ignored on import.
    public var labels: [String]?
}

/// A field value: a number (number, count, rating, duration in minutes), a boolean, a string
/// (text) or an array of option ids (scale and single choice: one; multiple choice: one or more).
public enum ExportScalar: Codable, Equatable, Sendable {
    case number(Double)
    case bool(Bool)
    case text(String)
    case options([UUID])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let text = try? container.decode(String.self) {
            self = .text(text)
        } else {
            self = .options(try container.decode([UUID].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .text(let s): try container.encode(s)
        case .options(let ids): try container.encode(ids)
        }
    }
}

/// How dates are written in an export.
public enum ExportDates {
    /// `YYYY-MM-DD`.
    public static func day(_ day: LocalDay) -> String {
        String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    /// `YYYY-MM-DD` only (no time); nil otherwise.
    public static func parseDay(_ text: String) -> LocalDay? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return LocalDay(key: y * 10000 + m * 100 + d)
    }

    /// ISO 8601 with milliseconds and the offset of `timeZone`: `2026-11-30T12:32:13.456+08:00`.
    /// Rounded to the millisecond; `parseTimestamp` reads it back to the same millisecond.
    public static func timestamp(_ date: Date, in timeZone: TimeZone) -> String {
        let milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let (seconds, fraction) = milliseconds.quotientAndRemainder(dividingBy: 1000)
        let wholeSeconds = fraction < 0 ? seconds - 1 : seconds
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        var text = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(wholeSeconds)))
        if text.hasSuffix("Z") { text = String(text.dropLast()) + "+00:00" }
        let split = text.index(text.startIndex, offsetBy: 19)   // after `YYYY-MM-DDTHH:MM:SS`
        return text[..<split] + String(format: ".%03d", (fraction + 1000) % 1000) + text[split...]
    }

    /// ISO 8601 date and time with an offset (`Z` or `±HH:MM`), with or without fractional
    /// seconds; the fraction is kept to the millisecond.
    public static func parseTimestamp(_ text: String) -> Date? {
        var whole = text
        var milliseconds = 0.0
        if let dot = text.firstIndex(of: "."), text.distance(from: text.startIndex, to: dot) == 19 {
            let digits = text[text.index(after: dot)...].prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, let value = Double("0." + digits) else { return nil }
            milliseconds = (value * 1000).rounded()
            whole = String(text[..<dot]) + String(text[text.index(after: dot)...].dropFirst(digits.count))
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: whole) else { return nil }
        return Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000 + milliseconds) / 1000)
    }
}
