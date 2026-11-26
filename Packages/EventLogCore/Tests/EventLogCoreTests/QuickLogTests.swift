import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Siri and the widget log through `quickLog`: it must never bypass required fields or log into
/// an archived (or deleted) project.
@MainActor private struct QuickLogFixture {
    let context: ModelContext
    let projects: ProjectService
    let entries: EntryService

    init() throws {
        context = ModelContext(try Store.container(inMemory: true))
        projects = ProjectService(context: context)
        entries = EntryService(context: context)
    }

    func entryCount() throws -> Int { try context.fetchCount(FetchDescriptor<Entry>()) }
}

@Test @MainActor func quickLogLogsAPlainProjectOnce() throws {
    let fx = try QuickLogFixture()
    let project = try fx.projects.createProject(name: "Cola")
    let outcome = try fx.entries.quickLog(projectID: project.id)
    guard case .logged(let entry) = outcome else {
        Issue.record("expected .logged, got \(outcome)")
        return
    }
    #expect(entry.project === project)
    #expect(try fx.entryCount() == 1)
}

@Test @MainActor func quickLogRefusesAProjectWithRequiredFields() throws {
    let fx = try QuickLogFixture()
    let project = try fx.projects.createProject(name: "Pain")
    let field = try fx.projects.addField(to: project, name: "Level", type: .rating)
    field.isRequired = true
    try fx.context.save()

    #expect(try fx.entries.quickLog(projectID: project.id) == .needsDetails(projectName: "Pain"))
    #expect(try fx.entryCount() == 0)
}

@Test @MainActor func quickLogIgnoresADisabledRequiredField() throws {
    let fx = try QuickLogFixture()
    let project = try fx.projects.createProject(name: "Pain")
    let field = try fx.projects.addField(to: project, name: "Level", type: .rating)
    field.isRequired = true
    field.isDisabled = true
    try fx.context.save()

    guard case .logged = try fx.entries.quickLog(projectID: project.id) else {
        Issue.record("a disabled required field is not required")
        return
    }
    #expect(try fx.entryCount() == 1)
}

@Test @MainActor func quickLogRefusesAnArchivedProject() throws {
    let fx = try QuickLogFixture()
    let project = try fx.projects.createProject(name: "Cola")
    try fx.projects.setArchived(project, true)

    #expect(try fx.entries.quickLog(projectID: project.id) == .projectNotFound)
    #expect(try fx.entryCount() == 0)
}

@Test @MainActor func quickLogRefusesAMissingProject() throws {
    let fx = try QuickLogFixture()
    #expect(try fx.entries.quickLog(projectID: UUID()) == .projectNotFound)
    #expect(try fx.entryCount() == 0)
}
