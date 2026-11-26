import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

@MainActor
struct HomeModelTests {
    private func makeModel(
        toastDuration: Duration = .seconds(5), onChange: @escaping () -> Void = {}
    ) throws -> (HomeModel, ModelContainer) {
        let container = try Store.container(inMemory: true)
        return (HomeModel(context: container.mainContext, toastDuration: toastDuration, projectListDidChange: onChange), container)
    }

    @Test func tapLogsOneEntryAndShowsToast() throws {
        let (model, container) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        #expect(project.entries?.count == 1)
        #expect(model.toast?.projectName == "Cola")
        #expect(model.summary(for: project).todayCount == 1)
        _ = container
    }

    @Test func undoDeletesTheEntryAndClearsToast() throws {
        let (model, container) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        model.undo()
        #expect(project.entries?.isEmpty == true)
        #expect(model.toast == nil)
        _ = container
    }

    @Test func secondTapReplacesToastAndUndoRemovesOnlyTheLatest() throws {
        let (model, container) = try makeModel()
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        let first = try #require(model.toast).entry
        model.tap(project)
        #expect(model.toast?.entry !== first)
        model.undo()
        #expect(project.entries?.count == 1)
        _ = container
    }

    @Test func tapOnProjectWithRequiredFieldAsksInsteadOfLogging() throws {
        let (model, container) = try makeModel()
        let project = try #require(model.createProject(name: "Pain"))
        let field = try ProjectService(context: container.mainContext).addField(to: project, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(project)
        #expect(model.pendingRequired === project)
        #expect(project.entries?.isEmpty == true)
        #expect(model.toast == nil)
    }

    @Test func completingRequiredFieldsClosesTheSheetAndShowsTheToast() throws {
        let (model, container) = try makeModel()
        let project = try #require(model.createProject(name: "Pain"))
        let field = try ProjectService(context: container.mainContext).addField(to: project, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(project)
        let entry = try EntryService(context: container.mainContext).log(project, on: nil, values: [field.id: .number(3)])
        model.completeRequired(entry)
        #expect(model.pendingRequired == nil)
        #expect(model.toast?.entry === entry)
        #expect(model.toast?.projectName == "Pain")
        #expect(model.summary(for: project).todayCount == 1)
    }

    @Test func toastDismissesItselfAfterTheDuration() async throws {
        let (model, container) = try makeModel(toastDuration: .milliseconds(50))
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        #expect(model.toast != nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.toast == nil)
        #expect(project.entries?.count == 1)
        _ = container
    }

    @Test func newToastRestartsTheTimer() async throws {
        let (model, container) = try makeModel(toastDuration: .milliseconds(300))
        let project = try #require(model.createProject(name: "Cola"))
        model.tap(project)
        try await Task.sleep(for: .milliseconds(200))
        model.tap(project)
        try await Task.sleep(for: .milliseconds(200))   // 400ms after the first tap, 200ms after the second
        #expect(model.toast != nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.toast == nil)
        _ = container
    }

    @Test func projectListChangesNotifyShortcuts() throws {
        var notified = 0
        let (model, container) = try makeModel { notified += 1 }
        let project = try #require(model.createProject(name: "Cola"))
        #expect(notified == 1)
        try ProjectService(context: container.mainContext).setArchived(project, true)
        model.projectListChanged()
        #expect(notified == 2)
        #expect(model.projects.isEmpty)
    }

    @Test func moveReordersAndPersists() throws {
        let (model, container) = try makeModel()
        let a = try #require(model.createProject(name: "A"))
        _ = try #require(model.createProject(name: "B"))
        let c = try #require(model.createProject(name: "C"))
        model.move(c, onto: a)
        #expect(model.projects.map(\.name) == ["C", "A", "B"])
        _ = container
    }
}
