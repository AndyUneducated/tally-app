import Foundation

/// A CSV file to import: the header row and the records after it.
public struct CSVTable: Equatable, Sendable {
    /// Column names, trimmed; a blank one is "Column 3" (1-based).
    public var header: [String]
    public var rows: [CSVRecord]

    /// The first record is the header. Throws `ImportError.emptyCSV` without at least one row after it.
    public init(records: [CSVRecord]) throws {
        guard let first = records.first, records.count > 1 else { throw ImportError.emptyCSV }
        let width = records.map(\.fields.count).max() ?? 0
        header = (0..<width).map { index in
            let name = index < first.fields.count ? first.fields[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            return name.isEmpty ? "Column \(index + 1)" : name
        }
        rows = Array(records.dropFirst())
    }

    /// The trimmed cell, "" when the row is short.
    public func cell(_ row: CSVRecord, _ column: Int) -> String {
        column < row.fields.count ? row.fields[column].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    /// The non-empty cells of a column, trimmed.
    public func values(in column: Int) -> [String] {
        rows.map { cell($0, column) }.filter { !$0.isEmpty }
    }

    /// A column named date / 日期 (any case), else the first whose cells all read as dates.
    public var suggestedDateColumn: Int? {
        let names: Set<String> = ["date", "日期", "day", "日子"]
        if let named = header.firstIndex(where: { names.contains($0.lowercased()) }) { return named }
        return header.indices.first { column in
            let values = values(in: column)
            return !values.isEmpty && values.allSatisfy { CSVDate.parse($0) != nil }
        }
    }

    /// The type a new field for this column gets, by what at least 90% of its non-empty cells read
    /// as (the rest are skipped and listed on import): a number; a duration in minutes or `H:MM`; yes or
    /// no (yes/no, true/false, 是/否 …); else at most 8 distinct values of which one repeats →
    /// single choice; else text. A duration column may mix plain minutes with `H:MM`.
    /// nil for an empty column.
    public func inferredType(of column: Int) -> FieldType? {
        let values = values(in: column)
        guard !values.isEmpty else { return nil }
        func mostly(_ reads: (String) -> Bool) -> Bool {
            Double(values.filter(reads).count) >= 0.9 * Double(values.count)
        }
        if mostly({ CSVValues.number($0) != nil }) { return .number }
        // Minutes, some written as h:mm ("45", "1:30").
        if values.contains(where: { $0.contains(":") }), mostly({ CSVValues.minutes($0) != nil }) { return .duration }
        if mostly({ CSVValues.bool($0) != nil && CSVValues.number($0) == nil }) { return .boolean }
        // A few labels that come back are choices; values that never repeat are free text.
        let distinct = Set(values).count
        return distinct <= 8 && distinct < values.count ? .singleChoice : .text
    }
}

/// A date cell: the day as written, and the instant when the cell has a time of day.
public struct CSVDate: Equatable, Sendable {
    public var day: LocalDay
    public var time: Date?
    /// The time was written with `Z` or an offset, so it is an exact instant wherever it is read.
    public var isExact = false

    /// `YYYY-MM-DD`, `YYYY/MM/DD` (month and day may have one digit), or either followed by a
    /// time (`T` or a space, `HH:MM[:SS[.fff]]`, optional `Z` / `±HH:MM`). Without an offset the time
    /// is read in `calendar`'s time zone.
    public static func parse(_ text: String, calendar: Calendar = .current) -> CSVDate? {
        let pattern = /^(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})(?:[T ](\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?\s*(Z|[+-]\d{2}:?\d{2})?)?$/
        guard let match = text.trimmingCharacters(in: .whitespaces).wholeMatch(of: pattern),
              let year = Int(match.1), let month = Int(match.2), let dayNumber = Int(match.3),
              let day = LocalDay(key: year * 10000 + month * 100 + dayNumber) else { return nil }
        guard let hourText = match.4, let hour = Int(hourText), let minute = Int(match.5 ?? "") else {
            return CSVDate(day: day, time: nil)
        }
        let second = match.6.flatMap { Int($0) } ?? 0
        guard hour < 24, minute < 60, second < 60 else { return nil }
        let fraction = match.7.flatMap { Double("0." + $0) } ?? 0
        var zone = calendar.timeZone
        if let offset = match.8 {
            if offset == "Z" {
                zone = TimeZone(secondsFromGMT: 0)!
            } else {
                let digits = offset.dropFirst().filter(\.isNumber)
                guard digits.count == 4, let hh = Int(digits.prefix(2)), let mm = Int(digits.suffix(2)),
                      let fixed = TimeZone(secondsFromGMT: (offset.first == "-" ? -1 : 1) * (hh * 3600 + mm * 60)) else { return nil }
                zone = fixed
            }
        }
        var zoned = Calendar(identifier: .gregorian)
        zoned.timeZone = zone
        let components = DateComponents(year: year, month: month, day: dayNumber, hour: hour, minute: minute, second: second)
        guard let instant = zoned.date(from: components) else { return nil }
        return CSVDate(day: day, time: instant.addingTimeInterval(fraction), isExact: match.8 != nil)
    }
}

/// Cell readers shared by inference and import.
enum CSVValues {
    /// `12`, `-3.5`, `+1e3`; `.` as the decimal separator, no grouping.
    static func number(_ text: String) -> Double? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII }), let value = Double(text), value.isFinite else { return nil }
        return value
    }

    static func bool(_ text: String) -> Bool? {
        switch text.lowercased() {
        case "true", "yes", "y", "1", "是", "对": true
        case "false", "no", "n", "0", "否", "不": false
        default: nil
        }
    }

    /// Minutes: a number, or `H:MM`.
    static func minutes(_ text: String) -> Double? {
        if let number = number(text) { return number }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        // In Double: a huge hour count must not overflow (it is then out of range, not a crash).
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, (0..<60).contains(m) else { return nil }
        return Double(h) * 60 + Double(m)
    }
}
