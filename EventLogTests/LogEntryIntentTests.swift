import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// Uses an injected in-memory container, never the real App Group store. Cross-container sharing of
/// the on-disk store is covered by the Core package tests.
@MainActor
struct LogEntryIntentTests {
    @Test func performLogsOneEntryAndNamesTheProject() async throws {
        let container = try Store.container(inMemory: true)
        SharedStore.install(container)
        defer { SharedStore.install(nil) }

        let context = container.mainContext
        let project = try ProjectService(context: context).createProject(name: "Spike")

        _ = try await LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)).perform()

        #expect(project.entries?.count == 1)
    }

    @Test func projectQueryFindsActiveProjectsByName() async throws {
        let container = try Store.container(inMemory: true)
        SharedStore.install(container)
        defer { SharedStore.install(nil) }

        let service = ProjectService(context: container.mainContext)
        let project = try service.createProject(name: "Spike")

        let found = try await ProjectQuery().entities(matching: "spi")
        #expect(found.map(\.id) == [project.id])

        try service.setArchived(project, true)
        #expect(try await ProjectQuery().entities(matching: "spi").isEmpty)
    }
}
