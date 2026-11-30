import Foundation

public enum ImportError: Error, Equatable {
    /// A Since export of a format major version this app does not know (written by a newer app).
    case unsupportedVersion(String)
    /// JSON that is not a Since export.
    case notASinceExport
    /// A ZIP archive without `data.json`.
    case noDataFile
    /// A damaged archive, or a file that is neither ZIP, JSON nor text.
    case unreadable
    /// A Since export whose content does not make sense (a bad date, an unknown field type …).
    case invalidData(String)
    /// A CSV file without a header and at least one row.
    case emptyCSV
    /// The CSV import's target project no longer exists.
    case projectNotFound
    /// A new project for a CSV import needs a name.
    case emptyProjectName
    /// The file, or what it would unpack to, is over the import limit (256 MB).
    case tooLarge
    /// A CSV import plan maps two columns onto the same field.
    case fieldMappedTwice
}

/// What a picked file holds: a Since export (a ZIP archive or its bare `data.json`) or a CSV table.
public enum ImportSource: Sendable {
    case since(ExportDocument)
    case csv(CSVTable)

    /// The largest file an import reads (and the most a ZIP archive may unpack to).
    public static let sizeLimit = ZipReader.defaultLimit

    /// Pure and `Sendable`: run it off the main actor, it can take a while on a big file.
    public static func read(_ data: Data) throws -> ImportSource {
        guard data.count <= sizeLimit else { throw ImportError.tooLarge }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06]) {
            // Only `data.json` is unpacked (at the top, or inside a folder when the archive was
            // re-zipped on a Mac); the CSV copies are never needed to import.
            let candidates: [ZipFile]
            do {
                candidates = try ZipReader.files(in: data, including: { $0 == "data.json" || $0.hasSuffix("/data.json") })
            } catch ZipError.tooLarge {
                throw ImportError.tooLarge
            } catch {
                throw ImportError.unreadable
            }
            guard let json = candidates.min(by: { $0.path.count < $1.path.count }) else { throw ImportError.noDataFile }
            return .since(try document(from: json.data))
        }
        let firstByte = data.drop { [0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF].contains($0) }.first
        if firstByte == UInt8(ascii: "{") {
            return .since(try document(from: data))
        }
        let records: [CSVRecord]
        do { records = try CSV.parse(data) } catch { throw ImportError.unreadable }
        return .csv(try CSVTable(records: records))
    }

    /// Checks the format and its major version before decoding the rest, so a file from a newer app
    /// says so rather than looking damaged.
    static func document(from data: Data) throws -> ExportDocument {
        struct Header: Decodable {
            var format: String?
            var formatVersion: String?
        }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw ImportError.unreadable }
        guard header.format == ExportDocument.formatName, let version = header.formatVersion else {
            throw ImportError.notASinceExport
        }
        let major = version.split(separator: ".", maxSplits: 1).first.flatMap { Int($0) }
        guard major == ExportDocument.supportedMajorVersion else { throw ImportError.unsupportedVersion(version) }
        do {
            return try decoder.decode(ExportDocument.self, from: data)
        } catch {
            throw ImportError.invalidData(String(describing: error))
        }
    }
}
