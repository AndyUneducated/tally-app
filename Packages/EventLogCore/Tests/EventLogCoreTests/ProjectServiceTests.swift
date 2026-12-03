import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private struct Fixture {
    let context: ModelContext
    let service: ProjectService
    let entries: EntryService

    init() throws {
        let container = try Store.container(inMemory: true)
        context = ModelContext(container)
        service = ProjectService(context: context)
        entries = EntryService(context: context)
    }

    func projectCount() throws -> Int { try context.fetchCount(FetchDescriptor<Project>()) }
    func fieldCount() throws -> Int { try context.fetchCount(FetchDescriptor<FieldDefinition>()) }
    func valueCount() throws -> Int { try context.fetchCount(FetchDescriptor<FieldValue>()) }
}

@Test @MainActor func nameIsTrimmedAndBlankRejected() throws {
    let fx = try Fixture()
    let first = try fx.service.createProject(name: "  头疼 ")
    #expect(first.name == "头疼")
    #expect(throws: ProjectServiceError.emptyName) {
        try fx.service.createProject(name: "   ")
    }
    #expect(try fx.projectCount() == 1)
    let second = try fx.service.createProject(name: "头疼")
    #expect(try fx.projectCount() == 2)
    #expect(second.name == first.name)
    #expect(second.id != first.id)
}

@Test @MainActor func renameTrimsAndRejectsBlank() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    try fx.service.rename(p, to: "  B ")
    #expect(p.name == "B")
    #expect(throws: ProjectServiceError.emptyName) {
        try fx.service.rename(p, to: " \n")
    }
    #expect(p.name == "B")
}

@Test @MainActor func colorsAreAssignedWithoutRepeatUntilPaletteExhausted() throws {
    let fx = try Fixture()
    var colors: [Int] = []
    for i in 0..<ProjectService.paletteCount {
        colors.append(try fx.service.createProject(name: "P\(i)").colorIndex)
    }
    #expect(Set(colors) == Set(0..<ProjectService.paletteCount))
    let eleventh = try fx.service.createProject(name: "P10")
    #expect((0..<ProjectService.paletteCount).contains(eleventh.colorIndex))
}

@Test @MainActor func exhaustedPaletteReusesLeastUsedColor() throws {
    let fx = try Fixture()
    for i in 0..<ProjectService.paletteCount { try fx.service.createProject(name: "P\(i)") }
    // Every color used once; the 11th takes the smallest index (0), making it the most used.
    let eleventh = try fx.service.createProject(name: "P10")
    #expect(eleventh.colorIndex == 0)
    // Now colors 1...9 are used once and 0 twice, so the 12th must not pick 0.
    let twelfth = try fx.service.createProject(name: "P11")
    #expect(twelfth.colorIndex == 1)
}

@Test @MainActor func newProjectGoesLast_andReorderPersists() throws {
    let fx = try Fixture()
    let a = try fx.service.createProject(name: "A")
    let b = try fx.service.createProject(name: "B")
    let c = try fx.service.createProject(name: "C")
    #expect(try fx.service.activeProjects().map(\.id) == [a.id, b.id, c.id])
    #expect(a.sortIndex < b.sortIndex && b.sortIndex < c.sortIndex)

    try fx.service.reorder([c, a, b])
    #expect(try fx.service.activeProjects().map(\.id) == [c.id, a.id, b.id])
    // Persisted: visible from a fresh context on the same store.
    let fresh = ModelContext(fx.context.container)
    let stored = try fresh.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))
    #expect(stored.map(\.id) == [c.id, a.id, b.id])

    let d = try fx.service.createProject(name: "D")
    #expect(try fx.service.activeProjects().map(\.id) == [c.id, a.id, b.id, d.id])
}

@Test @MainActor func archivedProjectsLeaveActiveList() throws {
    let fx = try Fixture()
    let a = try fx.service.createProject(name: "A")
    let b = try fx.service.createProject(name: "B")
    try fx.service.setArchived(a, true)
    #expect(try fx.service.activeProjects().map(\.id) == [b.id])
    #expect(try fx.service.archivedProjects().map(\.id) == [a.id])
    try fx.service.setArchived(a, false)
    #expect(try fx.service.activeProjects().map(\.id) == [a.id, b.id])
    #expect(try fx.service.archivedProjects().isEmpty)
}

@Test @MainActor func deleteProjectRemovesItsFieldsEntriesAndValues() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "n", type: .number)
    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.number(1), for: f, in: e)
    try fx.service.delete(p)
    #expect(try fx.projectCount() == 0)
    #expect(try fx.fieldCount() == 0)
    #expect(try fx.valueCount() == 0)
    #expect(try fx.context.fetchCount(FetchDescriptor<Entry>()) == 0)
}

@Test @MainActor func addFieldAppendsAndTrimsName() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f1 = try fx.service.addField(to: p, name: " 程度 ", type: .scale)
    let f2 = try fx.service.addField(to: p, name: "备注", type: .text)
    #expect(f1.name == "程度")
    #expect(f1.type == .scale)
    #expect(f1.sortIndex < f2.sortIndex)
    #expect(fx.service.activeFields(of: p).map(\.id) == [f1.id, f2.id])
    #expect(throws: ProjectServiceError.emptyName) {
        try fx.service.addField(to: p, name: "  ", type: .text)
    }
    #expect(try fx.fieldCount() == 2)
}

@Test @MainActor func reorderFieldsPersists() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let a = try fx.service.addField(to: p, name: "a", type: .text)
    let b = try fx.service.addField(to: p, name: "b", type: .text)
    try fx.service.reorderFields([b, a])
    #expect(fx.service.activeFields(of: p).map(\.id) == [b.id, a.id])
}

@Test @MainActor func typeChangeAllowedOnlyWithoutData() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "n", type: .number)
    #expect(!fx.service.hasData(f))
    try fx.service.changeType(of: f, to: .count)
    #expect(f.type == .count)

    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.number(3), for: f, in: e)
    #expect(fx.service.hasData(f))
    #expect(throws: ProjectServiceError.typeLockedByData) {
        try fx.service.changeType(of: f, to: .rating)
    }
    #expect(f.type == .count)
}

@Test @MainActor func fieldWithDataCanBeDisabledKeepingItsValues() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "n", type: .number)
    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.number(3), for: f, in: e)

    f.isDisabled = true
    try fx.context.save()
    #expect(fx.service.activeFields(of: p).isEmpty)
    #expect(try fx.valueCount() == 1)
}

@Test @MainActor func fieldWithDataIsDeletedWithItsValuesAndTheEntryStays() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "n", type: .number)
    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.number(3), for: f, in: e)
    try fx.service.deleteField(f)
    #expect(try fx.fieldCount() == 0)
    #expect(try fx.valueCount() == 0)
    #expect((e.values ?? []).isEmpty)
    #expect((p.entries ?? []).count == 1)
}

@Test @MainActor func fieldWithoutDataIsDeleted() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "n", type: .number)
    try fx.service.deleteField(f)
    #expect(try fx.fieldCount() == 0)
    #expect((p.fields ?? []).isEmpty)
}

@Test @MainActor func removedOptionStaysReadableInHistory() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "诱因", type: .multiTag)
    let used = try fx.service.addOption(to: f, label: "熬夜")
    let unused = try fx.service.addOption(to: f, label: "咖啡")
    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.options([used.id]), for: f, in: e)

    try fx.service.removeOption(used.id, from: f)
    let kept = try #require(f.options.first { $0.id == used.id })
    #expect(kept.isRemoved)
    #expect(!fx.service.activeOptions(of: f).contains { $0.id == used.id })
    guard case .options(let ids)? = fx.entries.input(for: f, in: e) else {
        Issue.record("expected options input"); return
    }
    #expect(ids.contains(used.id))
    #expect(f.options.first { $0.id == ids[0] }?.label == "熬夜")

    try fx.service.removeOption(unused.id, from: f)
    #expect(!f.options.contains { $0.id == unused.id })
}

@Test @MainActor func addingDuplicateOptionReturnsExistingAndRestoresRemoved() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "诱因", type: .singleChoice)
    let a = try fx.service.addOption(to: f, label: " Coffee ")
    #expect(a.label == "Coffee")
    #expect(f.options.count == 1)

    // Same label, different case: returns the existing option, adds nothing.
    let dup = try fx.service.addOption(to: f, label: "coffee")
    #expect(dup.id == a.id)
    #expect(f.options.count == 1)

    // Removed option with the same label is restored, not duplicated.
    let e = try fx.entries.logNow(p)
    try fx.entries.setValue(.options([a.id]), for: f, in: e)
    try fx.service.removeOption(a.id, from: f)
    #expect(fx.service.activeOptions(of: f).isEmpty)
    let restored = try fx.service.addOption(to: f, label: "COFFEE")
    #expect(restored.id == a.id)
    #expect(!restored.isRemoved)
    #expect(f.options.count == 1)
    #expect(fx.service.activeOptions(of: f).map(\.id) == [a.id])
}

@Test @MainActor func blankOptionLabelRejected() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "x", type: .multiTag)
    #expect(throws: ProjectServiceError.emptyName) {
        try fx.service.addOption(to: f, label: "  ")
    }
    #expect(f.options.isEmpty)
}

@Test @MainActor func activeOptionsKeepOrderAndSkipRemoved() throws {
    let fx = try Fixture()
    let p = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: p, name: "x", type: .scale)
    let a = try fx.service.addOption(to: f, label: "low")
    let b = try fx.service.addOption(to: f, label: "mid")
    let c = try fx.service.addOption(to: f, label: "high")
    try fx.service.removeOption(b.id, from: f)
    #expect(fx.service.activeOptions(of: f).map(\.id) == [a.id, c.id])
}
