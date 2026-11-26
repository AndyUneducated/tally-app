import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// A failed write started from the detail or Settings page must raise `saveFailed` (those pages
/// present the alert) and must leave the page and the data as they were.
@MainActor
struct DetailPageFailureTests {
    private struct Refused: Error {}

    @MainActor private final class FailSwitch {
        var failing = false
    }

    private func makeModel() throws -> (HomeModel, ModelContainer, FailSwitch) {
        let container = try Store.container(inMemory: true)
        let failSwitch = FailSwitch()
        let model = HomeModel(
            context: container.mainContext, projectListDidChange: {},
            beforeWrite: { if failSwitch.failing { throw Refused() } })
        return (model, container, failSwitch)
    }

    @Test func failedDeleteKeepsThePageAndTheProjectAndRaisesTheAlert() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        failSwitch.failing = true

        let page = ProjectDetailPage()
        #expect(page.delete(project, in: model) == false)
        #expect(page.isGone == false)
        #expect(model.saveFailed)
        #expect(try ProjectService(context: container.mainContext).activeProjects().count == 1)
        #expect(project.entries?.count == 1)

        failSwitch.failing = false
        model.saveFailed = false
        #expect(page.delete(project, in: model))
        #expect(page.isGone)
        #expect(model.saveFailed == false)
    }

    @Test func failedArchiveKeepsTheProjectActive() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        failSwitch.failing = true
        #expect(ProjectDetailPage().archive(project, in: model) == false)
        #expect(model.saveFailed)
        #expect(project.isArchived == false)
        _ = container
    }

    @Test func failedHistoryDeleteAndPastEntryRaiseTheAlert() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        let entry = try #require(project.entries?.first)
        failSwitch.failing = true

        model.delete(entry)
        #expect(model.saveFailed)
        #expect(project.entries?.count == 1)

        model.saveFailed = false
        #expect(model.logPast(project, on: LocalDay.today()) == nil)
        #expect(model.saveFailed)
        #expect(project.entries?.count == 1)
        _ = container
    }
}
