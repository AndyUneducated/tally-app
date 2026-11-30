import Foundation

/// One CSV record and the line of the file it starts on (1-based; the header is line 1).
public struct CSVRecord: Equatable, Sendable {
    public var line: Int
    public var fields: [String]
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

    static func records(in text: String) -> [CSVRecord] {
        var records: [CSVRecord] = []
        var fields: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var line = 1
        var recordLine = 1
        var recordHasContent = false
        let scalars = Array(text.unicodeScalars)
        var index = 0

        func endField() {
            fields.append(String(field))
            field = String.UnicodeScalarView()
        }
        func endRecord() {
            endField()
            if recordHasContent { records.append(CSVRecord(line: recordLine, fields: fields)) }
            fields = []
            recordHasContent = false
        }

        while index < scalars.count {
            let c = scalars[index]
            if inQuotes {
                if c == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    if c == "\n" || (c == "\r" && !(index + 1 < scalars.count && scalars[index + 1] == "\n")) { line += 1 }
                    field.append(c)
                }
            } else {
                switch c {
                case "\"":
                    inQuotes = true
                    recordHasContent = true
                case ",":
                    recordHasContent = true
                    endField()
                case "\r", "\n":
                    if c == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                    endRecord()
                    line += 1
                    recordLine = line
                default:
                    if !recordHasContent { recordLine = line }
                    recordHasContent = true
                    field.append(c)
                }
            }
            index += 1
        }
        endRecord()
        return records
    }
}
