import Foundation

/// One backup: a complete copy of the store at a moment.
public struct Backup: Identifiable, Equatable, Sendable {
    public enum Reason: String, Sendable, CaseIterable {
        case daily, manual
        /// Made right before the change they are named after.
        case update, delete, `import`, restore
    }

    public let url: URL
    public let date: Date
    public let reason: Reason
    public let projects: Int
    public let entries: Int

    public var id: URL { url }
}

/// The app's own backups: copies of the store in a folder only the app uses. The widget neither
/// makes nor reads them. Copying takes milliseconds, so one is made right before anything that
/// removes or replaces data.
public struct BackupStore: Sendable {
    public static let dailyLimit = 10
    public static let manualLimit = 10
    /// Those made before an update, an import, a restore or a deletion, together.
    public static let otherLimit = 10
    static let dailyInterval: TimeInterval = 24 * 3600

    let storeURL: URL
    let folder: URL

    /// - Parameter folder: `Backups` in the app's Application Support by default.
    public init(storeURL: URL, folder: URL? = nil) {
        self.storeURL = storeURL
        self.folder = folder ?? URL.applicationSupportDirectory.appending(path: "Backups", directoryHint: .isDirectory)
    }

    /// Copies the store now. Throws when there is nothing to copy or it cannot be read.
    @discardableResult
    public func make(_ reason: Backup.Reason, now: Date = .now) throws -> Backup {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder.appending(path: Self.fileName(now, reason))
        var date = now
        while FileManager.default.fileExists(atPath: url.path) {   // two within one second
            date += 1
            url = folder.appending(path: Self.fileName(date, reason))
        }
        try StoreFile.copy(storeURL, to: url)
        guard let backup = read(url) else {
            try? FileManager.default.removeItem(at: url)
            throw CocoaError(.fileReadCorruptFile)
        }
        prune()
        return backup
    }

    /// The daily backup: once a day, when the store changed since the newest backup and has
    /// something in it. Returns whether one was made.
    @discardableResult
    public func makeDailyIfDue(now: Date = .now) throws -> Bool {
        let all = list().filter { $0.date <= now }   // made while the clock was wrong: not a reason to wait
        if let last = all.first(where: { $0.reason == .daily }), now.timeIntervalSince(last.date) < Self.dailyInterval { return false }
        if let newest = all.first?.date, let changed = lastChange(), changed <= newest { return false }
        guard try StoreFile.counts(in: storeURL).projects > 0 else { return false }
        try make(.daily, now: now)
        return true
    }

    /// Newest first; files that are not readable backups are left out.
    public func list() -> [Backup] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.map { folder.appending(path: $0) }.compactMap(read).sorted { ($0.date, $0.url.path) > ($1.date, $1.url.path) }
    }

    // MARK: - When the store will not open

    /// Puts `backup` (nil: nothing, for a new store) where a store that cannot be opened is. The
    /// unreadable files are moved into the backup folder, never deleted, and moved back if this fails.
    /// Only for a store nobody has open.
    public func replaceUnreadableStore(with backup: Backup?, now: Date = .now) throws {
        let files = FileManager.default
        let aside = folder.appending(path: "Unreadable-\(Self.stamp(now))-\(UUID().uuidString.prefix(4))", directoryHint: .isDirectory)
        try files.createDirectory(at: aside, withIntermediateDirectories: true)
        var moved: [(from: URL, to: URL)] = []
        do {
            for part in StoreFile.parts(of: storeURL) where files.fileExists(atPath: part.path) {
                let target = aside.appending(path: part.lastPathComponent)
                try files.moveItem(at: part, to: target)
                moved.append((part, target))
            }
            if let backup { try files.copyItem(at: backup.url, to: storeURL) }
        } catch {
            try? files.removeItem(at: storeURL)
            for move in moved { try? files.moveItem(at: move.to, to: move.from) }
            throw error
        }
    }

    /// The store's files as they are, zipped, to hand to someone who can look inside.
    public func rawStoreArchive() throws -> Data {
        let files = try StoreFile.parts(of: storeURL)
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { ZipFile(path: $0.lastPathComponent, data: try Data(contentsOf: $0)) }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        return ZipWriter.archive(files)
    }

    // MARK: - Private

    private func lastChange() -> Date? {
        StoreFile.parts(of: storeURL).prefix(2).compactMap {
            try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date
        }.max()
    }

    private func prune() {
        let all = list()
        let daily = all.filter { $0.reason == .daily }.dropFirst(Self.dailyLimit)
        let manual = all.filter { $0.reason == .manual }.dropFirst(Self.manualLimit)
        let other = all.filter { $0.reason != .daily && $0.reason != .manual }.dropFirst(Self.otherLimit)
        for old in daily + manual + other { try? FileManager.default.removeItem(at: old.url) }
    }

    private func read(_ url: URL) -> Backup? {
        let name = url.deletingPathExtension().lastPathComponent
        guard url.pathExtension == "store", let dash = name.lastIndex(of: "-"),
              let reason = Backup.Reason(rawValue: String(name[name.index(after: dash)...])),
              let date = Self.date(fromStamp: String(name[..<dash])),
              let counts = try? StoreFile.counts(in: url) else { return nil }
        return Backup(url: url, date: date, reason: reason, projects: counts.projects, entries: counts.entries)
    }

    private static func fileName(_ date: Date, _ reason: Backup.Reason) -> String { "\(stamp(date))-\(reason.rawValue).store" }

    /// `20261225-233015`, in UTC, so names sort by time wherever the phone is.
    private static func stamp(_ date: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02d-%02d%02d%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    private static func date(fromStamp text: String) -> Date? {
        let parts = text.split(separator: "-")
        guard parts.count == 2, parts[0].count == 8, parts[1].count == 6, let day = Int(parts[0]), let time = Int(parts[1])
        else { return nil }
        return utc.date(from: DateComponents(year: day / 10000, month: day / 100 % 100, day: day % 100,
                                             hour: time / 10000, minute: time / 100 % 100, second: time % 100))
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}
