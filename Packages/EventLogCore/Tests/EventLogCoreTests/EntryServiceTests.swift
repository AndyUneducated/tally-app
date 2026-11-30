import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private struct Fixture {
    let context: ModelContext
    let container: ModelContainer
    let project: Project
    let service: EntryService

    init() throws {
        container = try Store.container(inMemory: true)
        context = ModelContext(container)
        project = Project()
        context.insert(project)
        service = EntryService(context: context)
    }

    @discardableResult
    func addField(_ type: FieldType, required: Bool = false, disabled: Bool = false, sortIndex: Int = 0) throws -> FieldDefinition {
        let f = FieldDefinition()
        context.insert(f)
        f.project = project
        f.type = type
        f.isRequired = required
        f.isDisabled = disabled
        f.sortIndex = sortIndex
        try context.save()
        return f
    }

    func valueCount() throws -> Int { try context.fetchCount(FetchDescriptor<FieldValue>()) }
    func entryCount() throws -> Int { try context.fetchCount(FetchDescriptor<Entry>()) }
}

private func calendar(_ zone: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: zone)!
    return c
}

@Test @MainActor func logNowStoresDayAndTimeWithoutValues() throws {
    let fx = try Fixture()
    let now = ISO8601DateFormatter().date(from: "2026-11-26T17:00:00Z")!
    let cal = calendar("Asia/Shanghai")   // local 2026-11-27 01:00
    let entry = try fx.service.logNow(fx.project, now: now, calendar: cal)
    #expect(entry.day == LocalDay(year: 2026, month: 11, day: 27))
    #expect(entry.occurredAt == now)
    #expect((entry.values ?? []).isEmpty)
}

@Test @MainActor func rapidTapsCreateSeparateEntriesAndUndoRemovesOnlyLast() throws {
    let fx = try Fixture()
    let now = Date.now
    let a = try fx.service.logNow(fx.project, now: now)
    let b = try fx.service.logNow(fx.project, now: now)
    let c = try fx.service.logNow(fx.project, now: now)
    #expect((fx.project.entries ?? []).count == 3)
    try fx.service.delete(c)
    let remaining = Set((fx.project.entries ?? []).map(\.id))
    #expect(remaining.count == 2)
    #expect(remaining == [a.id, b.id])
}

@Test @MainActor func logPastHasNoTime() throws {
    let fx = try Fixture()
    let entry = try fx.service.logPast(fx.project, on: LocalDay(year: 2026, month: 11, day: 20))
    #expect(entry.dayKey == 20261120)
    #expect(entry.occurredAt == nil)
}

@Test @MainActor func setValueNilRemovesRow() throws {
    let fx = try Fixture()
    let f = try fx.addField(.boolean)
    let entry = try fx.service.logNow(fx.project)
    try fx.service.setValue(.bool(false), for: f, in: entry)
    #expect(fx.service.input(for: f, in: entry) == .bool(false))
    #expect(try fx.valueCount() == 1)
    try fx.service.setValue(nil, for: f, in: entry)
    #expect(fx.service.input(for: f, in: entry) == nil)
    #expect(try fx.valueCount() == 0)
}

@Test @MainActor func setValueOverwritesExistingRow() throws {
    let fx = try Fixture()
    let f = try fx.addField(.number)
    let entry = try fx.service.logNow(fx.project)
    try fx.service.setValue(.number(1), for: f, in: entry)
    try fx.service.setValue(.number(2), for: f, in: entry)
    #expect(fx.service.input(for: f, in: entry) == .number(2))
    #expect(try fx.valueCount() == 1)
}

@Test @MainActor func blankTextAndEmptyOptionsMeanUnset() throws {
    let fx = try Fixture()
    let text = try fx.addField(.text)
    let tags = try fx.addField(.multiTag)
    let entry = try fx.service.logNow(fx.project)
    try fx.service.setValue(.text("   "), for: text, in: entry)
    try fx.service.setValue(.options([]), for: tags, in: entry)
    #expect(try fx.valueCount() == 0)
    // Existing values are removed by blank input too.
    try fx.service.setValue(.text("hi"), for: text, in: entry)
    #expect(try fx.valueCount() == 1)
    try fx.service.setValue(.text(" \n"), for: text, in: entry)
    #expect(try fx.valueCount() == 0)
}

@Test @MainActor func singleChoiceKeepsOnlyFirstOption() throws {
    let fx = try Fixture()
    let f = try fx.addField(.singleChoice)
    let entry = try fx.service.logNow(fx.project)
    let a = UUID(), b = UUID()
    try fx.service.setValue(.options([a, b]), for: f, in: entry)
    #expect(fx.service.input(for: f, in: entry) == .options([a]))
}

@Test @MainActor func typeMismatchThrows() throws {
    let fx = try Fixture()
    let f = try fx.addField(.boolean)
    let entry = try fx.service.logNow(fx.project)
    try fx.service.setValue(.bool(true), for: f, in: entry)
    #expect(throws: EntryServiceError.typeMismatch) {
        try fx.service.setValue(.number(1), for: f, in: entry)
    }
    #expect(fx.service.input(for: f, in: entry) == .bool(true))
}

@Test @MainActor func logWithMissingRequiredCreatesNothing() throws {
    let fx = try Fixture()
    let f = try fx.addField(.number, required: true)
    #expect(throws: EntryServiceError.missingRequired([f.id])) {
        try fx.service.log(fx.project, on: nil, values: [:])
    }
    #expect(try fx.entryCount() == 0)
}

@Test @MainActor func logWithValuesStoresThem() throws {
    let fx = try Fixture()
    let f = try fx.addField(.number, required: true)
    let entry = try fx.service.log(fx.project, on: nil, values: [f.id: .number(3)])
    #expect(fx.service.input(for: f, in: entry) == .number(3))
    #expect(entry.occurredAt != nil)
    #expect(fx.service.missingRequiredFields(in: entry).isEmpty)
}

@Test @MainActor func logWithTypeMismatchCreatesNothing() throws {
    let fx = try Fixture()
    let f = try fx.addField(.boolean)
    #expect(throws: EntryServiceError.typeMismatch) {
        try fx.service.log(fx.project, on: nil, values: [f.id: .text("x")])
    }
    #expect(try fx.entryCount() == 0)
}

@Test @MainActor func disabledRequiredFieldIsNotRequired() throws {
    let fx = try Fixture()
    try fx.addField(.number, required: true, disabled: true)
    #expect(fx.service.requiredFields(of: fx.project).isEmpty)
    #expect(fx.service.missingRequiredFields(in: try fx.service.logNow(fx.project)).isEmpty)
}

@Test @MainActor func requiredFieldsSortedAndMissingReported() throws {
    let fx = try Fixture()
    let second = try fx.addField(.text, required: true, sortIndex: 2)
    let first = try fx.addField(.number, required: true, sortIndex: 1)
    try fx.addField(.text, required: false, sortIndex: 0)
    #expect(fx.service.requiredFields(of: fx.project).map(\.id) == [first.id, second.id])
    let entry = try fx.service.logNow(fx.project)
    #expect(fx.service.missingRequiredFields(in: entry).map(\.id) == [first.id, second.id])
    try fx.service.setValue(.number(1), for: first, in: entry)
    #expect(fx.service.missingRequiredFields(in: entry).map(\.id) == [second.id])
}

@Test @MainActor func moveChangesDayAndKeepsTheTimeOfDay() throws {
    let fx = try Fixture()
    let entry = try fx.service.logNow(fx.project)
    let before = try #require(entry.occurredAt)
    try fx.service.move(entry, to: LocalDay(year: 2026, month: 11, day: 1))
    #expect(entry.dayKey == 20261101)
    let after = try #require(entry.occurredAt)
    #expect(Calendar.current.dateComponents([.hour, .minute], from: after)
            == Calendar.current.dateComponents([.hour, .minute], from: before))
}

/// Mutates `NSTimeZone.default`, so it lives in its own serialized suite.
@Suite(.serialized) @MainActor struct TimeZoneChangeTests {
    @Test func dayStaysFixedWhenDeviceTimeZoneChanges() throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        let fx = try Fixture()
        let now = ISO8601DateFormatter().date(from: "2026-11-26T17:00:00Z")!   // Shanghai 11-27 01:00, New York 11-26 12:00
        let id = try fx.service.logNow(fx.project, now: now, calendar: calendar("Asia/Shanghai")).id

        NSTimeZone.default = TimeZone(identifier: "America/New_York")!
        let fresh = ModelContext(fx.container)
        let entry = try #require(try fresh.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.id == id })).first)
        #expect(entry.day == LocalDay(year: 2026, month: 11, day: 27))
    }
}
