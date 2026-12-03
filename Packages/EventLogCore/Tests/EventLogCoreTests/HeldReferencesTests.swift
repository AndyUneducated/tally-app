import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// Live views hold model objects (Home's projects, a detail page's project, an open entry sheet's
/// entry and fields, the editor's project). After ANY refused save, every held object and every
/// relationship must still be readable, the change must be gone, and a retry must not duplicate.
/// Each scenario forces one kind of write to fail, then reads everything.
@MainActor
struct HeldReferencesTests {
    struct Refused: Error {}
    @MainActor final class Switch { var failing = false }

    enum Scenario: String, CaseIterable, Sendable {
        case logNow, logPast, logWithValues, setNewValue, overwriteValue, clearValue, deleteEntry, moveEntry
        case createProject, renameProject, archiveProject, deleteProject, reorderProjects
        case addField, deleteField, deleteFieldWithData, draftDeleteFieldWithData, changeType, changeRatingMax, reorderFields
        case addOption, renameOption, removeOption, reorderOptions
        case draftApplyExisting, draftApplyNew
        case repeatedMixed, everythingTwiceWithSuccessesBetween
    }

    /// Everything a screen might be holding.
    @MainActor struct Held {
        let container: ModelContainer
        let context: ModelContext
        let failSwitch: Switch
        let projects: ProjectService
        let entries: EntryService
        let project: Project, other: Project
        let number: FieldDefinition, scale: FieldDefinition, unused: FieldDefinition, rating: FieldDefinition
        let entry: Entry, second: Entry
        let value: FieldValue
        let levels: [UUID]

        init() throws {
            container = try Store.container(inMemory: true)
            let context = container.mainContext
            self.context = context
            let failSwitch = Switch()
            self.failSwitch = failSwitch
            let save: (ModelContext) throws -> Void = { saving in
                if failSwitch.failing { throw Refused() }
                try saving.save()
            }
            let projects = ProjectService(context: context, save: save)
            let entries = EntryService(context: context, save: save)
            self.projects = projects
            self.entries = entries
            let project = try projects.createProject(name: "Headache")
            self.project = project
            other = try projects.createProject(name: "Other")
            let number = try projects.addField(to: project, name: "Temperature", type: .number)
            self.number = number
            let scale = try projects.addField(to: project, name: "Severity", type: .scale)
            self.scale = scale
            levels = [try projects.addOption(to: scale, label: "Mild").id, try projects.addOption(to: scale, label: "Severe").id]
            unused = try projects.addField(to: project, name: "Notes", type: .text)
            rating = try projects.addField(to: project, name: "Pain", type: .rating)
            let entry = try entries.logNow(project)
            self.entry = entry
            try entries.setValue(.number(38), for: number, in: entry)
            value = try #require(entry.values?.first)
            second = try entries.logPast(project, on: LocalDay(year: 2026, month: 11, day: 1))
        }

        /// Reads every held object and relationship; returns a fingerprint of what it saw.
        func readAll() -> String {
            var parts: [String] = []
            for p in [project, other] {
                parts.append("\(p.name)|\(p.isArchived)|\(p.sortIndex)|\(p.colorIndex)|\(p.tracksTime)"
                             + "|f\(p.fields?.count ?? -1)|e\(p.entries?.count ?? -1)")
                for f in (p.fields ?? []).sorted(by: { $0.sortIndex < $1.sortIndex }) { _ = f.name; _ = f.values?.count; _ = f.project?.name }
                for e in p.entries ?? [] { _ = e.dayKey; _ = e.values?.count; _ = e.project?.name }
            }
            for f in [number, scale, unused, rating] {
                parts.append("\(f.name)|\(f.type)|\(f.ratingMax)|\(f.sortIndex)|\(f.options.map(\.label))|\(f.options.map(\.isRemoved))"
                             + "|\(f.unit ?? "nil")|\(f.decimals)|\(f.isRequired)|\(f.isDisabled)|v\(f.values?.count ?? -1)|\(f.project?.name ?? "nil")")
            }
            for e in [entry, second] {
                parts.append("\(e.dayKey)|\(e.occurredAt != nil)|v\(e.values?.count ?? -1)|\(e.project?.name ?? "nil")")
                for v in (e.values ?? []).sorted(by: { ($0.field?.sortIndex ?? 0) < ($1.field?.sortIndex ?? 0) }) {
                    parts.append("  \(v.number.map { "\($0)" } ?? "nil")|\(v.bool.map { "\($0)" } ?? "nil")|\(v.text ?? "nil")"
                                 + "|\(v.optionIDs.count)|\(v.field?.name ?? "nil")|\(v.entry?.dayKey ?? -1)")
                }
            }
            parts.append("\(value.number ?? -1)|\(value.entry?.dayKey ?? -1)|\(value.field?.name ?? "nil")")
            return parts.joined(separator: "\n")
        }

        func counts() throws -> [Int] {
            [try context.fetchCount(FetchDescriptor<Project>()), try context.fetchCount(FetchDescriptor<FieldDefinition>()),
             try context.fetchCount(FetchDescriptor<Entry>()), try context.fetchCount(FetchDescriptor<FieldValue>())]
        }

        func storedCounts() throws -> [Int] {
            let fresh = ModelContext(container)
            return [try fresh.fetchCount(FetchDescriptor<Project>()), try fresh.fetchCount(FetchDescriptor<FieldDefinition>()),
                    try fresh.fetchCount(FetchDescriptor<Entry>()), try fresh.fetchCount(FetchDescriptor<FieldValue>())]
        }

        /// One refused write of the given kind.
        func failOnce(_ scenario: Scenario) throws {
            failSwitch.failing = true
            defer { failSwitch.failing = false }
            switch scenario {
            case .logNow: try entries.logNow(project)
            case .logPast: try entries.logPast(project, on: LocalDay(year: 2026, month: 10, day: 1))
            case .logWithValues: try entries.log(project, on: nil, values: [number.id: .number(37), scale.id: .options([levels[0]])])
            case .setNewValue: try entries.setValue(.options([levels[1]]), for: scale, in: entry)
            case .overwriteValue: try entries.setValue(.number(40), for: number, in: entry)
            case .clearValue: try entries.setValue(nil, for: number, in: entry)
            case .deleteEntry: try entries.delete(entry)
            case .moveEntry: try entries.move(entry, to: LocalDay(year: 2026, month: 9, day: 9))
            case .createProject: try projects.createProject(name: "New")
            case .renameProject: try projects.rename(project, to: "Migraine")
            case .archiveProject: try projects.setArchived(project, true)
            case .deleteProject: try projects.delete(project)
            case .reorderProjects: try projects.reorder([other, project])
            case .addField: try projects.addField(to: project, name: "Extra", type: .count)
            case .deleteField: try projects.deleteField(unused)
            case .deleteFieldWithData: try projects.deleteField(number)
            case .draftDeleteFieldWithData:
                var draft = ProjectDraft(project: project, service: ProjectService(context: context))
                _ = draft.removeField(id: number.id)
                try draft.apply(in: context, beforeSave: { throw Refused() })
            case .changeType: try projects.changeType(of: unused, to: .count)
            case .changeRatingMax: try projects.changeRatingMax(of: rating, to: 10)
            case .reorderFields: try projects.reorderFields([rating, unused, scale, number])
            case .addOption: try projects.addOption(to: scale, label: "Medium")
            case .renameOption: try projects.renameOption(levels[0], in: scale, to: "Light")
            case .removeOption: try projects.removeOption(levels[1], from: scale)
            case .reorderOptions: try projects.reorderOptions(of: scale, to: levels.reversed())
            case .draftApplyExisting:
                var draft = ProjectDraft(project: project, service: ProjectService(context: context))
                draft.name = "Renamed"
                draft.colorIndex = 7
                draft.addField(name: "Added", type: .boolean)
                _ = draft.removeField(id: unused.id)
                draft.moveFields(fromOffsets: [0], toOffset: draft.fields.count)
                try draft.apply(in: context, beforeSave: { throw Refused() })
            case .draftApplyNew:
                var draft = ProjectDraft(suggestedColorIndex: 3)
                draft.name = "Fresh"
                draft.addField(name: "Level", type: .scale)
                try draft.apply(in: context, beforeSave: { throw Refused() })
            case .repeatedMixed:
                // No reads in between: SwiftData's lazy relationship snapshots must survive
                // several rollbacks in a row (a plain `rollback()` crashes here).
                for kind in [Scenario.logPast, .logNow, .deleteEntry, .setNewValue, .clearValue, .deleteProject,
                             .createProject, .logNow, .draftApplyExisting, .moveEntry] {
                    #expect(throws: (any Error).self) { try failOnce(kind) }
                }
                throw Refused()
            case .everythingTwiceWithSuccessesBetween:
                // Each single kind twice, unread, with a successful write to another project between
                // some of them (a save that succeeds after undone failures must commit nothing extra).
                let singles = Scenario.allCases.filter { $0 != .repeatedMixed && $0 != .everythingTwiceWithSuccessesBetween }
                for (index, kind) in (singles + singles).enumerated() {
                    #expect(throws: (any Error).self) { try failOnce(kind) }
                    if index % 3 == 0 {
                        try projects.rename(other, to: "Other")   // a successful, no-op save
                    }
                }
                throw Refused()
            }
        }
    }

    static func check(_ scenario: Scenario) throws {
        // The expected picture comes from an identical, separate store, so the held objects are
        // not read (and their relationships not resolved) before the failure, as in the app,
        // where a save is often followed by a failure before anything re-reads the objects.
        let before = try Held().readAll()
        let held = try Held()
        let countsBefore = try held.counts()
        let storedBefore = try held.storedCounts()
        let snapshotBefore = try StoreSnapshot(held.container)   // a fresh context: held objects stay unread

        #expect(throws: (any Error).self) { try held.failOnce(scenario) }

        // Every held object and relationship is still readable and unchanged.
        #expect(held.readAll() == before, "\(scenario): held objects changed or broke")
        #expect(try held.counts() == countsBefore, "\(scenario): context counts changed")
        #expect(try held.storedCounts() == storedBefore, "\(scenario): store changed")
        #expect(held.project.isDeleted == false && held.entry.isDeleted == false && held.value.isDeleted == false)

        #expect(try StoreSnapshot(held.container) == snapshotBefore, "\(scenario): the store changed")

        // Nothing pending commits later: a later successful save leaves every attribute as it was.
        try held.context.save()
        #expect(try held.storedCounts() == storedBefore, "\(scenario): a pending change was committed later")
        #expect(try StoreSnapshot(held.container) == snapshotBefore, "\(scenario): a pending change changed data on the next save")
        #expect(held.readAll() == before, "\(scenario): a pending change surfaced on the next save")

        // A retry of a write works once.
        try held.entries.logNow(held.project)
        #expect(try held.storedCounts()[2] == storedBefore[2] + 1)
        _ = held.readAll()
    }

    @Test(arguments: Scenario.allCases)
    func heldReferencesSurviveARefusedSave(_ scenario: Scenario) throws {
        // `HELD_SCENARIO` runs just one, in its own process (a crash would take the others down).
        if let only = ProcessInfo.processInfo.environment["HELD_SCENARIO"], only != scenario.rawValue { return }
        try Self.check(scenario)
    }

    /// A successful delete of a field with data while screens hold its entry and value: everything
    /// held stays readable, the entry stays, and only that field's value is gone.
    @Test func deletingAFieldWithDataLeavesHeldEntriesReadable() throws {
        let held = try Held()
        _ = held.readAll()
        var draft = ProjectDraft(project: held.project, service: ProjectService(context: held.context))
        let removed = draft.removeField(id: held.number.id)
        #expect(removed)
        _ = try draft.apply(in: held.context)
        // Everything except the deleted field and its value (the app never reads those again).
        for p in [held.project, held.other] {
            _ = p.name
            for f in p.fields ?? [] { _ = f.name; _ = f.options; _ = f.values?.count }
            for e in p.entries ?? [] { _ = e.dayKey; for v in e.values ?? [] { _ = v.field?.name; _ = v.number } }
        }
        for f in [held.scale, held.unused, held.rating] { _ = f.options; _ = f.values?.count; _ = f.project?.name }
        for e in [held.entry, held.second] { _ = e.dayKey; _ = e.project?.name }
        #expect(held.entry.isDeleted == false)
        #expect((held.entry.values ?? []).isEmpty)
        #expect((held.project.fields ?? []).map(\.name).sorted() == ["Notes", "Pain", "Severity"])
        #expect(try held.storedCounts() == [2, 3, 2, 0])
    }
}
