import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Deleting something that is already gone (deleted twice, cascaded away with its project, or
/// removed by another context such as the widget's) must not crash and must leave counts right.
@MainActor
struct StoreDeleteTests {
    @MainActor struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let projects: ProjectService
        let entries: EntryService
        let project: Project
        let other: Project
        let field: FieldDefinition
        let entry: Entry

        init() throws {
            container = try Store.container(inMemory: true)
            context = container.mainContext
            projects = ProjectService(context: context)
            entries = EntryService(context: context)
            project = try projects.createProject(name: "A")
            other = try projects.createProject(name: "B")
            field = try projects.addField(to: project, name: "n", type: .number)
            entry = try entries.logNow(project)
            try entries.setValue(.number(1), for: field, in: entry)
            try entries.logNow(other)
        }

        func stored<T: PersistentModel>(_ type: T.Type) throws -> Int {
            try ModelContext(container).fetchCount(FetchDescriptor<T>())
        }
    }

    @Test func deletingTheSameEntryTwiceIsHarmless() throws {
        let fx = try Fixture()
        try fx.entries.delete(fx.entry)
        try fx.entries.delete(fx.entry)
        #expect(try fx.stored(Entry.self) == 1)
        #expect(try fx.stored(FieldValue.self) == 0)
        #expect(fx.project.entries?.isEmpty == true)
    }

    @Test func deletingAnEntryWhoseProjectWasDeletedIsHarmless() throws {
        let fx = try Fixture()
        try fx.projects.delete(fx.project)
        try fx.entries.delete(fx.entry)
        #expect(try fx.stored(Project.self) == 1)
        #expect(try fx.stored(Entry.self) == 1)
        #expect(try fx.stored(FieldValue.self) == 0)
        #expect(fx.other.entries?.count == 1)
    }

    @Test func deletingTheSameProjectTwiceIsHarmless() throws {
        let fx = try Fixture()
        try fx.projects.delete(fx.project)
        try fx.projects.delete(fx.project)
        #expect(try fx.stored(Project.self) == 1)
        #expect(try fx.stored(FieldDefinition.self) == 0)
        #expect(try fx.stored(Entry.self) == 1)
    }

    /// The widget (or Siri) deleted nothing today, but a row can vanish under a held object; the
    /// app's delete must then only bring its own context in line.
    @Test func deletingAnEntryAnotherContextAlreadyRemovedIsHarmless() throws {
        let fx = try Fixture()
        let elsewhere = ModelContext(fx.container)
        let id = fx.entry.persistentModelID
        elsewhere.delete(try #require(try elsewhere.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.persistentModelID == id })).first))
        try elsewhere.save()
        try fx.entries.delete(fx.entry)
        #expect(try fx.stored(Entry.self) == 1)
        #expect(try fx.context.fetchCount(FetchDescriptor<Entry>()) == 1)
        #expect(fx.other.entries?.count == 1)
        // The app keeps working on the same context afterwards.
        try fx.entries.logNow(fx.other)
        #expect(try fx.stored(Entry.self) == 2)
    }
}

/// A field a draft detached but never purged (the app was killed in between) is removed by the
/// purge the app runs at launch; nothing else changes.
@Test @MainActor func purgeRemovesOnlyDetachedFields() throws {
    let container = try Store.container(inMemory: true)
    let context = container.mainContext
    let projects = ProjectService(context: context)
    let entries = EntryService(context: context)
    let project = try projects.createProject(name: "A")
    let kept = try projects.addField(to: project, name: "kept", type: .number)
    let orphan = try projects.addField(to: project, name: "orphan", type: .text)
    let entry = try entries.logNow(project)
    try entries.setValue(.number(2), for: kept, in: entry)
    orphan.project = nil
    try context.save()

    ProjectService(context: ModelContext(container)).purgeDetachedFields()   // as at launch

    let fresh = ModelContext(container)
    #expect(try fresh.fetch(FetchDescriptor<FieldDefinition>()).map(\.name) == ["kept"])
    #expect(try fresh.fetchCount(FetchDescriptor<Project>()) == 1)
    #expect(try fresh.fetchCount(FetchDescriptor<Entry>()) == 1)
    #expect(try fresh.fetch(FetchDescriptor<FieldValue>()).map(\.number) == [2])
}
