import Foundation
import SQLite3

/// The store as a file. SwiftData offers no copy of a store in use, SQLite does.
enum StoreFile {
    struct Failure: Error { var message: String }

    /// The store and the files SQLite keeps beside it.
    static func parts(of url: URL) -> [URL] {
        ["", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
    }

    /// Writes a complete, compact copy, also while the app and the widget have the store open.
    /// Nothing is left at `destination` when it fails (a damaged store, no space).
    static func copy(_ source: URL, to destination: URL) throws {
        let partial = destination.appendingPathExtension("partial")
        try? FileManager.default.removeItem(at: partial)
        defer { try? FileManager.default.removeItem(at: partial) }
        try withDatabase(source) { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(database, "VACUUM INTO ?", -1, &statement, nil) == SQLITE_OK,
                  sqlite3_bind_text(statement, 1, partial.path, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE
            else { throw Failure(message: String(cString: sqlite3_errmsg(database))) }
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    /// Projects and entries in a store, without opening it with SwiftData (which could migrate it).
    static func counts(in url: URL) throws -> (projects: Int, entries: Int) {
        try withDatabase(url) { database in
            func count(_ table: String) throws -> Int {
                var statement: OpaquePointer?
                defer { sqlite3_finalize(statement) }
                guard sqlite3_prepare_v2(database, "SELECT count(*) FROM \(table)", -1, &statement, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW
                else { throw Failure(message: String(cString: sqlite3_errmsg(database))) }
                return Int(sqlite3_column_int64(statement, 0))
            }
            return (try count("ZPROJECT"), try count("ZENTRY"))
        }
    }

    private static func withDatabase<Result>(_ url: URL, _ body: (OpaquePointer) throws -> Result) throws -> Result {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let database else {
            throw Failure(message: "cannot open")
        }
        sqlite3_busy_timeout(database, 3000)
        return try body(database)
    }
}
