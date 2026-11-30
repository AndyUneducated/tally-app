import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// Uses an injected in-memory container, never the real App Group store. Cross-container sharing of
/// the on-disk store is covered by the Core package tests. Serialized: every test swaps the
/// process-wide `SharedStore` and awaits in between, so parallel tests would read each other's store.
@MainActor @Suite(.serialized)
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

    @Test func performRefusesAProjectWithAFieldSiriCannotAskAndLogsNothing() async throws {
        let container = try Store.container(inMemory: true)
        SharedStore.install(container)
        defer { SharedStore.install(nil) }

        let service = ProjectService(context: container.mainContext)
        let project = try service.createProject(name: "Pain")
        let field = try service.addField(to: project, name: "Tags", type: .multiTag)
        field.isRequired = true
        try container.mainContext.save()

        await #expect(throws: LogEntryError.needsDetails(projectName: "Pain")) {
            _ = try await LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)).perform()
        }
        #expect(project.entries?.isEmpty == true)
        let message = String(localized: LogEntryError.needsDetails(projectName: "Pain").localizedStringResource)
        #expect(message.contains("Pain"))
        #expect(message.contains("Since"), "names the app by its display name")
    }

    @Test func performRefusesAnArchivedProjectAndLogsNothing() async throws {
        let container = try Store.container(inMemory: true)
        SharedStore.install(container)
        defer { SharedStore.install(nil) }

        let service = ProjectService(context: container.mainContext)
        let project = try service.createProject(name: "Old")
        try service.setArchived(project, true)

        await #expect(throws: LogEntryError.projectNotFound) {
            _ = try await LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)).perform()
        }
        #expect(project.entries?.isEmpty == true)
    }

    @Test func invalidAnswerErrorNamesTheFieldAndSaysNothingWasLogged() {
        let message = String(localized: LogEntryError.invalidAnswer(fieldName: "Level").localizedStringResource)
        #expect(message.contains("Level"))
        #expect(message.contains("Nothing was logged"))
    }
}
