import Foundation
import SwiftData

/// Puts right the day keys that versions before 0.7 stored in the device's own calendar (Buddhist
/// 2569, Japanese 8, Chinese 43 …) instead of the Gregorian one. Only a key that cannot be what the
/// user meant is touched; anything ambiguous stays. Meant to run once over old data, not over days
/// this version wrote.
struct DayKeyRepair {
    private static let calendars: [Calendar.Identifier] = [
        .buddhist, .japanese, .republicOfChina, .chinese, .hebrew, .persian, .indian, .coptic, .ethiopicAmeteMihret,
        .ethiopicAmeteAlem, .islamicUmmAlQura, .islamicCivil, .islamicTabular, .islamic,
    ]
    private static let utc = TimeZone(identifier: "UTC")!
    /// How far back a day without a time is looked for.
    private static let years = 40

    private let today: LocalDay
    /// The device's calendar when it is not Gregorian: the likeliest one.
    private let device: Calendar.Identifier?
    /// Old key -> the latest day that was stored as it, per calendar; filled when first needed.
    private var tables: [Calendar.Identifier: [Int: LocalDay]] = [:]

    init(today: LocalDay = .today(), device: Calendar.Identifier = Calendar.current.identifier) {
        self.today = today
        self.device = Self.calendars.contains(device) ? device : nil
    }

    /// The key versions before 0.7 stored for `day` on a device using `calendar`.
    static func oldKey(_ day: LocalDay, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: day.date(calendar: calendar)!)
        return c.year! * 10000 + c.month! * 100 + c.day!
    }

    private static func calendar(_ identifier: Calendar.Identifier) -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = utc
        return calendar
    }

    /// The day `key` was meant to be, or nil to leave it as it is.
    mutating func day(for key: Int, occurredAt: Date?, createdAt: Date) -> LocalDay? {
        let stored = LocalDay(key: key)
        if let occurredAt {
            // Every day the instant was somewhere on Earth. A right key is one of them; a wrong one
            // is one of them written in another calendar.
            let days = Set([-12, 0, 14].map { hours in
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(secondsFromGMT: hours * 3600)!
                return LocalDay(date: occurredAt, calendar: calendar)
            })
            if let stored, days.contains(stored) { return nil }
            // The Islamic calendars differ from each other by a day: the device's own decides, then
            // the most used one (they are in that order).
            for id in (device.map { [$0] } ?? []) + Self.calendars {
                let calendar = Self.calendar(id)
                if let day = days.first(where: { Self.oldKey($0, calendar) == key }) { return day }
            }
        }
        let latest = today.adding(days: 1)
        if let stored, stored <= latest {
            // A real past day, so most likely right: only the device's own calendar may explain it
            // otherwise. Years 1 to 199 (Japanese, Chinese, Taiwan's) are nobody's records, though.
            let made = LocalDay(date: createdAt)
            guard stored.year < made.year - 2 else { return nil }
            let found = stored.year < 200 ? lookUp(key) : device.flatMap { table($0)[key] }
            guard let day = found, day <= made.adding(days: 1) else { return nil }
            // Ethiopic years are only 7 or 8 behind: such a key is also a plausible Gregorian day.
            if device == .ethiopicAmeteMihret, day < made.adding(days: -365) { return nil }
            return day
        }
        return lookUp(key)
    }

    /// The device's calendar first, then the others in order.
    private mutating func lookUp(_ key: Int) -> LocalDay? {
        for id in (device.map { [$0] } ?? []) + Self.calendars {
            if let day = table(id)[key] { return day }
        }
        return nil
    }

    private mutating func table(_ identifier: Calendar.Identifier) -> [Int: LocalDay] {
        if let table = tables[identifier] { return table }
        let calendar = Self.calendar(identifier)
        var table: [Int: LocalDay] = [:]
        // Oldest first, so where an era's years repeat the latest day wins.
        for back in stride(from: Self.years * 366, through: -1, by: -1) {
            let day = today.adding(days: -back)
            table[Self.oldKey(day, calendar)] = day
        }
        tables[identifier] = table
        return table
    }
}

extension EntryService {
    /// Repairs every entry's day key (see `DayKeyRepair`) in one save; returns how many changed. An
    /// entry whose time was on the wrong day moves along with its hour and minute.
    @discardableResult
    public func repairDayKeys(today: LocalDay = .today(), calendar: Calendar = .current) throws -> Int {
        var repair = DayKeyRepair(today: today, device: calendar.identifier)
        var fixes: [(entry: Entry, day: LocalDay)] = []
        for entry in try context.fetch(FetchDescriptor<Entry>()) {
            if let day = repair.day(for: entry.dayKey, occurredAt: entry.occurredAt, createdAt: entry.createdAt) {
                fixes.append((entry, day))
            }
        }
        guard !fixes.isEmpty else { return 0 }
        try rewrite(fixes, calendar: calendar)
        return fixes.count
    }
}
