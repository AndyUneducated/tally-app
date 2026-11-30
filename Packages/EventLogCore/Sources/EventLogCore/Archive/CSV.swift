import Foundation

/// One CSV record and the line of the file it starts on (1-based; the header is line 1).
public struct CSVRecord: Equatable, Sendable {
    public var line: Int
    public var fields: [String]
    /// A quote opened in this record was never closed: the quote was read as a plain character so
    /// the records after it survive, but the record itself is suspect.
    public var malformed = false
}

public enum CSVError: Error, Equatable {
    case unreadable
}

/// RFC 4180 CSV: comma-separated, CRLF line endings, fields quoted when they hold a comma, a quote,
/// a line break or leading/trailing spaces (so spreadsheet apps keep them), quotes doubled.
/// Written as UTF-8 with a BOM so Excel shows Chinese correctly.
public enum CSV {
    public static func escape(_ field: String) -> String {
        let needsQuotes = field.contains { $0 == "," || $0 == "\"" || $0.isNewline }
            || field.first == " " || field.last == " "
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Rows (the header first) as a UTF-8 file with BOM and CRLF after every row.
    public static func document(_ rows: [[String]]) -> Data {
        var text = ""
        for row in rows {
            text += row.map(escape).joined(separator: ",")
            text += "\r\n"
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }

    /// Reads UTF-8 (with or without BOM), else GB18030 (what Excel on a Chinese Windows saves).
    /// Accepts CRLF, LF or CR line endings and a missing final line break. Blank lines are skipped.
    public static func parse(_ data: Data) throws -> [CSVRecord] {
        try records(in: decode(data))
    }

    static func decode(_ data: Data) throws -> String {
        var body = data
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        if let text = String(data: body, encoding: .utf8) { return text }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let text = String(data: body, encoding: gb18030) { return text }
        throw CSVError.unreadable
    }

    /// RFC 4180 with two lenient rules: a quote opens a quoted field only as the field's first
    /// character (elsewhere it is a plain character), and a quote never closed does not swallow the
    /// rest of the file: parsing goes back to it, reads it as a plain character, and marks that
    /// record `malformed`.
    static func records(in text: String) -> [CSVRecord] {
        struct State {
            var records: [CSVRecord] = []
            var fields: [String] = []
            var field = String.UnicodeScalarView()
            var fieldStarted = false
            var line = 1
            var recordLine = 1
            var recordHasContent = false
            var recordMalformed = false
        }
        let scalars = Array(text.unicodeScalars)
        var state = State()
        var inQuotes = false
        /// Where the open quote is, and the state just before it, to go back to at the end of the text.
        /// (`state.records` is left out of the copy, so taking it never copies the records.)
        var quoteStart: (index: Int, state: State, recordCount: Int)?
        /// Quotes read as plain characters after an unclosed one was found.
        var literalQuotes = Set<Int>()
        var index = 0

        func endField() {
            state.fields.append(String(state.field))
            state.field = String.UnicodeScalarView()
            state.fieldStarted = false
        }
        func endRecord() {
            endField()
            if state.recordHasContent {
                var record = CSVRecord(line: state.recordLine, fields: state.fields)
                record.malformed = state.recordMalformed
                state.records.append(record)
            }
            state.fields = []
            state.recordHasContent = false
            state.recordMalformed = false
        }

        while true {
            guard index < scalars.count else {
                guard inQuotes, let start = quoteStart else { break }
                // Never closed: back to the quote, which is now a plain character.
                let kept = Array(state.records.prefix(start.recordCount))
                state = start.state
                state.records = kept
                state.recordMalformed = true
                literalQuotes.insert(start.index)
                inQuotes = false
                quoteStart = nil
                index = start.index
                continue
            }
            let c = scalars[index]
            if inQuotes {
                if c == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        state.field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                        quoteStart = nil
                    }
                } else {
                    if c == "\n" || (c == "\r" && !(index + 1 < scalars.count && scalars[index + 1] == "\n")) { state.line += 1 }
                    state.field.append(c)
                }
            } else {
                switch c {
                case "\"" where !state.fieldStarted && !literalQuotes.contains(index):
                    var snapshot = state
                    snapshot.records = []
                    quoteStart = (index, snapshot, state.records.count)
                    inQuotes = true
                    state.fieldStarted = true
                    if !state.recordHasContent { state.recordLine = state.line }
                    state.recordHasContent = true
                case ",":
                    state.recordHasContent = true
                    endField()
                case "\r", "\n":
                    if c == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                    endRecord()
                    state.line += 1
                    state.recordLine = state.line
                default:
                    if !state.recordHasContent { state.recordLine = state.line }
                    state.recordHasContent = true
                    state.fieldStarted = true
                    state.field.append(c)
                }
            }
            index += 1
        }
        endRecord()
        return state.records
    }
}
