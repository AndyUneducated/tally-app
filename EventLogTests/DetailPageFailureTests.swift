import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// A failed write started from the detail or Settings page must raise `saveFailed` (those pages
/// present the alert) and must leave the page and the data as they were. The store's save itself
/// is refused, after the change was made in the context, so the services' rollback is exercised.
@MainActor
struct DetailPageFailureTests {
    private struct Refused: Error {}

    @MainActor private final class FailSwitch {
        var failing = false
    }

    private func makeModel() throws -> (HomeModel, ModelContainer, FailSwitch) {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let failSwitch = FailSwitch()
        let model = HomeModel(
            context: context, projectListDidChange: {}, widgetsDidChange: {},
            save: { saving in
                if failSwitch.failing { throw Refused() }
                try saving.save()
            })
        return (model, container, failSwitch)
    }

    private func makeProject(_ name: String, in model: HomeModel, container: ModelContainer) throws -> Project {
        let project = try ProjectService(context: container.mainContext).createProject(name: name)
        model.projectListChanged()
        return project
    }

    /// Undo refused: the tray stays (its alert shows over it, Undo can be tried again) and the
    /// entry is still there.
    @Test func refusedUndoKeepsTheTrayAndTheEntry() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try makeProject("Cola", in: model, container: container)
        model.tap(project)
        let tray = try #require(model.tray)
        failSwitch.failing = true
        model.undo()
        #expect(model.saveFailed)
        #expect(model.tray?.id == tray.id)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Entry>()) == 1)
        #expect(model.summary(for: project).todayCount == 1)

        failSwitch.failing = false
        model.saveFailed = false
        model.undo()
        #expect(model.tray == nil)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Entry>()) == 0)
    }

    @Test func failedDeleteKeepsThePageAndTheProjectAndRaisesTheAlert() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try makeProject("Cola", in: model, container: container)
        model.tap(project)
        failSwitch.failing = true

        let page = ProjectDetailPage()
        #expect(page.delete(project, in: model) == false)
        #expect(page.isGone == false)
        #expect(model.saveFailed)
        #expect(try ProjectService(context: container.mainContext).activeProjects().count == 1)
        #expect(project.isDeleted == false)
        #expect(project.entries?.count == 1)
        #expect(container.mainContext.hasChanges == false)

        failSwitch.failing = false
        model.saveFailed = false
        #expect(page.delete(project, in: model))
        #expect(page.isGone)
        #expect(model.saveFailed == false)
    }

    @Test func failedArchiveKeepsTheProjectActive() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try makeProject("Cola", in: model, container: container)
        failSwitch.failing = true
        #expect(ProjectDetailPage().archive(project, in: model) == false)
        #expect(model.saveFailed)
        #expect(project.isArchived == false)
        #expect(model.projects.map(\.id) == [project.id])
        _ = container
    }

    @Test func failedHistoryDeleteAndPastEntryRaiseTheAlert() throws {
        let (model, container, failSwitch) = try makeModel()
        let project = try makeProject("Cola", in: model, container: container)
        model.tap(project)
        let entry = try #require(project.entries?.first)
        failSwitch.failing = true

        model.delete(entry)
        #expect(model.saveFailed)
        #expect(project.entries?.count == 1)
        #expect(entry.isDeleted == false)

        model.saveFailed = false
        #expect(model.logPast(project, on: LocalDay.today()) == nil)
        #expect(model.saveFailed)
        #expect(project.entries?.count == 1)

        // The refused one-tap log leaves nothing behind, so a retry logs exactly once.
        model.saveFailed = false
        model.tap(project)
        #expect(model.saveFailed)
        #expect(project.entries?.count == 1)
        failSwitch.failing = false
        model.tap(project)
        #expect(project.entries?.count == 2)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Entry>()) == 2)
    }
}
