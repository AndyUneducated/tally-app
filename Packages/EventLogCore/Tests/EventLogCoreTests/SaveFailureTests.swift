import Foundation
import SwiftData
import Testing
@_spi(Testing) @testable import EventLogCore

/// A save the store refuses must leave nothing pending: the context is rolled back, so the data
/// is as it was and a retry does not duplicate anything.
@MainActor private struct FailingStore {
    struct Refused: Error {}

    final class Switch {
        var failing = false
    }

    let container: ModelContainer
    let context: ModelContext
    let failSwitch = Switch()
    let entries: EntryService
    let projects: ProjectService

    init() throws {
        container = try Store.container(inMemory: true)
        let context = ModelContext(container)
        self.context = context
        let failSwitch = failSwitch
        let save: (ModelContext) throws -> Void = { saving in
            if failSwitch.failing { throw Refused() }
            try saving.save()
        }
        entries = EntryService(context: context, save: save)
        projects = ProjectService(context: context, save: save)
    }

    /// Nothing left pending would change the store: a successful save now writes nothing.
    func commitsNothingMore() throws -> Bool {
        let counts = [try storedCount(Project.self), try storedCount(FieldDefinition.self),
                      try storedCount(Entry.self), try storedCount(FieldValue.self)]
        let wasFailing = failSwitch.failing
        failSwitch.failing = false
        defer { failSwitch.failing = wasFailing }
        try context.save()
        return counts == [try storedCount(Project.self), try storedCount(FieldDefinition.self),
                          try storedCount(Entry.self), try storedCount(FieldValue.self)]
    }

    /// What a fresh context reads from the store, ignoring anything pending in `context`.
    func storedCount<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<T>())
    }
}

@Test @MainActor func failedLogNowLeavesNoEntryAndRetryCreatesExactlyOne() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Cola")
    store.failSwitch.failing = true

    #expect(throws: FailingStore.Refused.self) { try store.entries.logNow(project) }
    #expect(try store.context.fetchCount(FetchDescriptor<Entry>()) == 0)
    #expect(try store.storedCount(Entry.self) == 0)
    #expect((project.entries ?? []).isEmpty)
    #expect(try store.commitsNothingMore())

    store.failSwitch.failing = false
    try store.entries.logNow(project)
    #expect(try store.context.fetchCount(FetchDescriptor<Entry>()) == 1)
    #expect(try store.storedCount(Entry.self) == 1)
}

@Test @MainActor func failedDeleteLeavesTheEntryInPlace() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Cola")
    let entry = try store.entries.logNow(project)
    store.failSwitch.failing = true

    #expect(throws: FailingStore.Refused.self) { try store.entries.delete(entry) }
    #expect(entry.isDeleted == false)
    #expect(store.context.deletedModelsArray.isEmpty)
    #expect(try store.commitsNothingMore())
    #expect(try store.context.fetchCount(FetchDescriptor<Entry>()) == 1)
    #expect(try store.storedCount(Entry.self) == 1)
}

@Test @MainActor func failedSetValueLeavesTheOldValue() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Fever")
    let field = try store.projects.addField(to: project, name: "Temperature", type: .number)
    let entry = try store.entries.logNow(project)
    try store.entries.setValue(.number(1), for: field, in: entry)
    store.failSwitch.failing = true

    #expect(throws: FailingStore.Refused.self) { try store.entries.setValue(.number(2), for: field, in: entry) }
    #expect(store.entries.input(for: field, in: entry) == .number(1))
    #expect(throws: FailingStore.Refused.self) { try store.entries.setValue(nil, for: field, in: entry) }
    #expect(store.entries.input(for: field, in: entry) == .number(1))
    #expect(try store.storedCount(FieldValue.self) == 1)
    #expect(try store.commitsNothingMore())
}

@Test @MainActor func failedLogWithValuesCreatesNothing() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Fever")
    let field = try store.projects.addField(to: project, name: "Temperature", type: .number)
    store.failSwitch.failing = true

    #expect(throws: FailingStore.Refused.self) {
        try store.entries.log(project, on: nil, values: [field.id: .number(38)])
    }
    #expect(try store.context.fetchCount(FetchDescriptor<Entry>()) == 0)
    #expect(try store.context.fetchCount(FetchDescriptor<FieldValue>()) == 0)
}

@Test @MainActor func failedProjectWritesLeaveTheProjectAsItWas() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Cola")
    store.failSwitch.failing = true

    #expect(throws: FailingStore.Refused.self) { try store.projects.createProject(name: "Soda") }
    #expect(try store.context.fetchCount(FetchDescriptor<Project>()) == 1)

    #expect(throws: FailingStore.Refused.self) { try store.projects.setArchived(project, true) }
    #expect(project.isArchived == false)

    #expect(throws: FailingStore.Refused.self) { try store.projects.delete(project) }
    #expect(project.isDeleted == false)
    #expect(try store.context.fetchCount(FetchDescriptor<Project>()) == 1)
    #expect(try store.commitsNothingMore())

    store.failSwitch.failing = false
    try store.projects.createProject(name: "Soda")
    #expect(try store.storedCount(Project.self) == 2)
}

/// Regression: two refused saves in a row (a back-fill, then a one-tap log), then reading the
/// project's fields, crashed inside SwiftData after a plain `rollback()`.
@Test @MainActor func repeatedFailuresLeaveRelationshipsReadable() throws {
    let store = try FailingStore()
    let project = try store.projects.createProject(name: "Cola")
    let field = try store.projects.addField(to: project, name: "Temperature", type: .number)
    let entry = try store.entries.logNow(project)
    try store.entries.setValue(.number(1), for: field, in: entry)
    store.failSwitch.failing = true

    for _ in 0..<2 {
        #expect(throws: FailingStore.Refused.self) { try store.entries.logPast(project, on: LocalDay(year: 2026, month: 11, day: 1)) }
        #expect(throws: FailingStore.Refused.self) { try store.entries.logNow(project) }
        #expect(throws: FailingStore.Refused.self) { try store.entries.delete(entry) }
        #expect(throws: FailingStore.Refused.self) { try store.entries.setValue(nil, for: field, in: entry) }
        #expect(throws: FailingStore.Refused.self) { try store.projects.delete(project) }
    }
    #expect(project.fields?.count == 1)
    #expect(project.entries?.count == 1)
    #expect(entry.values?.count == 1)
    #expect(entry.project === project)
    #expect(field.values?.count == 1)
    #expect(store.entries.input(for: field, in: entry) == .number(1))

    store.failSwitch.failing = false
    try store.entries.logNow(project)
    #expect(try store.storedCount(Entry.self) == 2)
}
