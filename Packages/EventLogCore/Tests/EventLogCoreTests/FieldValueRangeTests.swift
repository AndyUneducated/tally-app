import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// One range for every way a number gets in, so whatever can be stored is also exported and
/// imported back. Before 0.6.12 a number field took any finite number while an import refused
/// |x| > 1e12: a 5e12 was stored, exported, then silently skipped on import.
@MainActor
struct FieldValueRangeTests {
    private let limit = FieldValueRange.limit

    // MARK: The rule

    @Test func boundariesPerType() {
        func ok(_ n: Double, _ type: FieldType, max: Int = 5) -> Bool { FieldValueRange.accepts(n, type: type, ratingMax: max) }
        #expect(ok(limit, .number) && ok(-limit, .number) && ok(0.5, .number))
        #expect(!ok(limit.nextUp, .number) && !ok(-limit.nextUp, .number) && !ok(.nan, .number) && !ok(.infinity, .number))
        #expect(ok(0, .count) && ok(limit, .count))
        #expect(!ok(-1, .count) && !ok(1.5, .count) && !ok(limit + 1, .count))
        #expect(ok(0, .duration) && ok(FieldValueRange.maxDurationMinutes, .duration) && ok(0.5, .duration))
        #expect(!ok(-1, .duration) && !ok(FieldValueRange.maxDurationMinutes + 1, .duration))
        #expect(ok(1, .rating) && ok(5, .rating) && ok(10, .rating, max: 10))
        #expect(!ok(0, .rating) && !ok(6, .rating) && !ok(2.5, .rating))
        for type in [FieldType.boolean, .text, .scale, .singleChoice, .multiTag] { #expect(!ok(1, type)) }
    }

    @Test func statisticsUseTheSameRule() {
        let number = StatsField(id: UUID(), name: "N", type: .number, isDisabled: false, sortIndex: 0, unit: nil,
                                decimals: 2, ratingMax: 5, options: [])
        #expect(number.accepts(limit))
        #expect(!number.accepts(limit * 2))
    }

    // MARK: Every way in

    private func store() throws -> (ModelContext, ProjectService, EntryService, Project) {
        let context = ModelContext(try Store.container(inMemory: true))
        let projects = ProjectService(context: context)
        return (context, projects, EntryService(context: context), try projects.createProject(name: "P"))
    }

    @Test func entryServiceRefusesOutOfRangeNumbersAndWritesNothing() throws {
        let (context, projects, entries, p) = try store()
        let amount = try projects.addField(to: p, name: "Amount", type: .number)
        let pills = try projects.addField(to: p, name: "Pills", type: .count)
        let lasted = try projects.addField(to: p, name: "Lasted", type: .duration)

        #expect(throws: EntryServiceError.valueOutOfRange) {
            try entries.log(p, on: LocalDay(year: 2026, month: 12, day: 1), values: [amount.id: .number(5e12)])
        }
        #expect(try context.fetch(FetchDescriptor<Entry>()).isEmpty)

        let entry = try entries.log(p, on: LocalDay(year: 2026, month: 12, day: 1), values: [amount.id: .number(limit)])
        #expect(throws: EntryServiceError.valueOutOfRange) { try entries.setValue(.number(-5e12), for: amount, in: entry) }
        #expect(throws: EntryServiceError.valueOutOfRange) { try entries.setValue(.number(limit + 1), for: pills, in: entry) }
        #expect(throws: EntryServiceError.valueOutOfRange) { try entries.setValue(.number(2e7), for: lasted, in: entry) }
        #expect(entries.input(for: amount, in: entry) == .number(limit))
        #expect(entries.input(for: pills, in: entry) == nil)
        #expect(entries.input(for: lasted, in: entry) == nil)
    }

    @Test func numberBoxTreatsTextBeyondTheLimitAsInvalid() {
        var state = NumberFieldText(stored: nil, decimals: 0, locale: Locale(identifier: "en_US"))
        #expect(state.userEdited("1000000000000") == .set(limit))
        #expect(!state.hasInvalidText)
        #expect(state.userEdited("5000000000000") == .none)
        #expect(state.hasInvalidText)
        #expect(state.userEdited("-5000000000000") == .none)
        #expect(state.commit(stored: limit) == .none)
        #expect(state.text == "1000000000000")
    }

    // MARK: The point: stored means it comes back

    @Test func valuesAtTheLimitsSurviveExportAndImport() throws {
        let (context, projects, entries, p) = try store()
        let amount = try projects.addField(to: p, name: "Amount", type: .number)
        let pills = try projects.addField(to: p, name: "Pills", type: .count)
        let lasted = try projects.addField(to: p, name: "Lasted", type: .duration)
        let stars = try projects.addField(to: p, name: "Stars", type: .rating)
        try projects.changeRatingMax(of: stars, to: 10)
        let day = LocalDay(year: 2026, month: 12, day: 1)
        try entries.log(p, on: day, values: [amount.id: .number(limit), pills.id: .number(limit),
                                              lasted.id: .number(FieldValueRange.maxDurationMinutes), stars.id: .number(10)])
        try entries.log(p, on: day, values: [amount.id: .number(-limit), pills.id: .number(0),
                                              lasted.id: .number(0), stars.id: .number(1)])

        let doc = try ExportService(context: context).document(of: .all)
        let target = try Store.container(inMemory: true)
        let summary = try ImportService(context: ModelContext(target)).importArchive(doc)
        #expect(summary.newValues == 8)
        #expect(summary.skippedValues == 0)
        #expect(try StoreSnapshot(target, millisecondDates: true) == StoreSnapshot(context.container, millisecondDates: true))
    }

    /// A value an older build stored beyond the range is still exported (nothing is hidden), and an
    /// import skips and counts it rather than failing the whole file.
    @Test func legacyOutOfRangeValueIsExportedAndSkippedOnImport() throws {
        let (context, projects, entries, p) = try store()
        let amount = try projects.addField(to: p, name: "Amount", type: .number)
        let entry = try entries.logPast(p, on: LocalDay(year: 2026, month: 12, day: 1))
        let legacy = FieldValue()
        context.insert(legacy)
        legacy.entry = entry
        legacy.field = amount
        legacy.number = 5e12
        try context.save()

        let doc = try ExportService(context: context).document(of: .all)
        #expect(doc.projects[0].entries[0].values.map(\.value) == [.number(5e12)])
        let summary = try ImportService(context: ModelContext(try Store.container(inMemory: true))).importArchive(doc)
        #expect(summary.newEntries == 1)
        #expect(summary.skippedValues == 1)
    }
}
