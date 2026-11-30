import Foundation
import SwiftData
@testable import EventLogCore

/// A store with every kind of data an export must carry: a project with all nine field types
/// (one disabled, one with a removed option), entries with every field set, one with nothing set,
/// one back-filled without a time, and an archived project whose name needs sanitising.
@MainActor
struct ExportFixture {
    let container: ModelContainer
    let context: ModelContext
    let projects: ProjectService
    let entries: EntryService
    var headache: Project
    var archived: Project
    var fields: [FieldType: FieldDefinition] = [:]

    static let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    init() throws {
        container = try Store.container(inMemory: true)
        context = ModelContext(container)
        projects = ProjectService(context: context)
        entries = EntryService(context: context)

        let projects = projects
        let headache = try projects.createProject(name: "头疼 Headache")
        self.headache = headache
        archived = headache   // replaced below
        headache.tracksTime = true
        headache.symbolName = "bolt.fill"
        headache.predictsNext = true
        headache.remindsWhenOverdue = true
        func add(_ name: String, _ type: FieldType, _ options: [String] = []) throws -> FieldDefinition {
            let field = try projects.addField(to: headache, name: name, type: type)
            for option in options { try projects.addOption(to: field, label: option) }
            return field
        }
        fields[.scale] = try add("程度", .scale, ["轻", "中", "重"])
        fields[.multiTag] = try add("Triggers", .multiTag, ["熬夜", "Stress", "Wine, red"])
        fields[.boolean] = try add("Took medicine", .boolean)
        fields[.rating] = try add("Pain", .rating)
        fields[.rating]!.ratingMax = 10
        fields[.number] = try add("Temperature", .number)
        fields[.number]!.unit = "°C"
        fields[.number]!.decimals = 1
        fields[.count] = try add("Pills", .count)
        fields[.duration] = try add("Lasted", .duration)
        fields[.singleChoice] = try add("Where", .singleChoice, ["Forehead", "Temple"])
        fields[.text] = try add("Notes", .text)
        try context.save()

        let f = fields
        let tags = f[.multiTag]!.options
        let now = Date(timeIntervalSince1970: 1_796_013_133.456)   // 2026-11-30 12:32:13.456 +08:00
        var shanghaiCalendar = Calendar(identifier: .gregorian)
        shanghaiCalendar.timeZone = Self.shanghai
        try entries.log(headache, on: nil, values: [
            f[.scale]!.id: .options([f[.scale]!.options[1].id]),
            f[.multiTag]!.id: .options([tags[0].id, tags[2].id]),
            f[.boolean]!.id: .bool(false),
            f[.rating]!.id: .number(7),
            f[.number]!.id: .number(38.5),
            f[.count]!.id: .number(2),
            f[.duration]!.id: .number(90),
            f[.singleChoice]!.id: .options([f[.singleChoice]!.options[1].id]),
            f[.text]!.id: .text("Woke up with it, \"bad\"\nsecond line"),
        ], now: now, calendar: shanghaiCalendar)
        _ = try entries.logPast(headache, on: LocalDay(year: 2026, month: 11, day: 28))   // nothing set

        // An option an entry uses is soft-removed; the field is then disabled.
        try projects.removeOption(tags[2].id, from: f[.multiTag]!)
        f[.duration]!.isDisabled = true
        try context.save()

        archived = try projects.createProject(name: "  Old/one: \"x\"? ")
        let note = try projects.addField(to: archived, name: "date", type: .text)
        try entries.log(archived, on: LocalDay(year: 2025, month: 1, day: 2), values: [note.id: .text(" spaced ")])
        try projects.setArchived(archived, true)
    }
}
