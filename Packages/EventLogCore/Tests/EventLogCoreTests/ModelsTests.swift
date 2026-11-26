import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@Test @MainActor func entryDayIsFixedAtCreation() throws {     // Review Focus 1
    let ctx = ModelContext(try Store.container(inMemory: true))
    let e = Entry(); e.dayKey = 20261126
    e.occurredAt = ISO8601DateFormatter().date(from: "2026-11-26T15:30:00Z")
    ctx.insert(e); try ctx.save()
    // 无论当前设备时区如何，day 只由 dayKey 决定
    #expect(e.day == LocalDay(year: 2026, month: 11, day: 26))
}

@Test @MainActor func deletingProjectCascades() throws {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let p = Project(); let f = FieldDefinition(); let e = Entry(); let v = FieldValue()
    ctx.insert(p); f.project = p; e.project = p; v.entry = e; v.field = f
    ctx.insert(f); ctx.insert(e); ctx.insert(v); try ctx.save()
    ctx.delete(p); try ctx.save()
    #expect(try ctx.fetchCount(FetchDescriptor<Entry>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<FieldDefinition>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<FieldValue>()) == 0)
}

@Test @MainActor func deletingEntryCascadesToItsValues() throws {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let p = Project(); let f = FieldDefinition(); let e = Entry(); let v = FieldValue()
    ctx.insert(p); f.project = p; e.project = p; v.entry = e; v.field = f
    ctx.insert(f); ctx.insert(e); ctx.insert(v); try ctx.save()
    ctx.delete(e); try ctx.save()
    #expect(try ctx.fetchCount(FetchDescriptor<FieldValue>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<FieldDefinition>()) == 1)
}

@Test @MainActor func deletingFieldCascadesToItsValues() throws {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let p = Project(); let f = FieldDefinition(); let e = Entry(); let v = FieldValue()
    ctx.insert(p); f.project = p; e.project = p; v.entry = e; v.field = f
    ctx.insert(f); ctx.insert(e); ctx.insert(v); try ctx.save()
    ctx.delete(f); try ctx.save()
    #expect(try ctx.fetchCount(FetchDescriptor<FieldValue>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<Entry>()) == 1)
}

@Test func fieldTypeWrapsRawValue() {
    let f = FieldDefinition(); f.type = .multiTag
    #expect(f.typeRaw == "multiTag")
}
