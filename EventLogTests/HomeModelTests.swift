import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

@MainActor
struct HomeModelTests {
    private func makeModel(
        toastDuration: Duration = .seconds(5), onChange: @escaping () -> Void = {},
        onWidgetChange: @escaping () -> Void = {}
    ) throws -> (HomeModel, ModelContainer) {
        let container = try Store.container(inMemory: true)
        let model = HomeModel(context: container.mainContext, toastDuration: toastDuration,
                              projectListDidChange: onChange, widgetsDidChange: onWidgetChange)
        return (model, container)
    }

    /// Projects are created the way the editor does it (a draft), then the grid is refreshed.
    private func makeProject(_ name: String, in model: HomeModel) throws -> Project {
        var draft = model.newDraft()
        draft.name = name
        #expect(model.save(draft))
        return try #require(model.projects.last { $0.name == name })
    }

    /// Polls until `condition` holds or `timeout` passes; returns whether it held.
    private func eventually(timeout: Duration = .seconds(10), _ condition: () -> Bool) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func tapLogsOneEntryAndShowsToast() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        #expect(project.entries?.count == 1)
        #expect(model.toast?.projectName == "Cola")
        #expect(model.summary(for: project).todayCount == 1)
        _ = container
    }

    @Test func undoDeletesTheEntryAndClearsToast() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        model.undo()
        #expect(project.entries?.isEmpty == true)
        #expect(model.toast == nil)
        _ = container
    }

    @Test func secondTapReplacesToastAndUndoRemovesOnlyTheLatest() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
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
        let project = try makeProject("Pain", in: model)
        let field = try ProjectService(context: container.mainContext).addField(to: project, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(project)
        #expect(model.pendingRequired === project)
        #expect(project.entries?.isEmpty == true)
        #expect(model.toast == nil)
    }

    @Test func completingRequiredFieldsClosesTheSheetAndShowsTheToast() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Pain", in: model)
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
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        #expect(model.toast != nil)
        #expect(try await eventually { model.toast == nil })
        #expect(project.entries?.count == 1)
        _ = container
    }

    /// Margins of a whole second either side, so a loaded machine cannot flip the result: the
    /// check runs 4 s after the first tap (its 3 s timer would have fired) and 2 s after the
    /// second (whose timer fires at 3 s).
    @Test func newToastRestartsTheTimer() async throws {
        let (model, container) = try makeModel(toastDuration: .seconds(3))
        let project = try makeProject("Cola", in: model)
        let clock = ContinuousClock()
        let firstTap = clock.now
        model.tap(project)
        try await Task.sleep(for: .seconds(2))
        model.tap(project)
        let secondTap = clock.now
        try await Task.sleep(until: firstTap + .seconds(4))
        let stillShowing = model.toast != nil
        if clock.now - secondTap < .seconds(3) {   // only meaningful while the second timer cannot have fired
            #expect(stillShowing, "the first tap's timer must not dismiss the second toast")
        }
        #expect(try await eventually { model.toast == nil })
        _ = container
    }

    @Test func projectListChangesNotifyShortcuts() throws {
        var notified = 0
        let (model, container) = try makeModel(onChange: { notified += 1 })
        let project = try makeProject("Cola", in: model)
        #expect(notified == 1)
        try ProjectService(context: container.mainContext).setArchived(project, true)
        model.projectListChanged()
        #expect(notified == 2)
        #expect(model.projects.isEmpty)
    }

    @Test func moveReordersAndPersists() throws {
        let (model, container) = try makeModel()
        let a = try makeProject("A", in: model)
        _ = try makeProject("B", in: model)
        let c = try makeProject("C", in: model)
        model.move(c, onto: a)
        #expect(model.projects.map(\.name) == ["C", "A", "B"])
        _ = container
    }

    @Test func savingAnEditorDraftCreatesTheProjectAndRefreshesHomeAndSiri() throws {
        var notified = 0
        let (model, container) = try makeModel(onChange: { notified += 1 })
        var draft = model.newDraft()
        draft.name = "理发"
        #expect(model.save(draft))
        #expect(model.projects.map(\.name) == ["理发"])
        #expect(notified == 1)
        _ = container
    }

    @Test func aDraftThatIsNeverSavedLeavesNothingAndNotifiesNobody() throws {
        var notified = 0
        let (model, container) = try makeModel(onChange: { notified += 1 })
        var draft = model.newDraft()
        draft.name = "半途"
        draft.addField(name: "x", type: .text)
        #expect(model.projects.isEmpty)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Project>()) == 0)
        #expect(notified == 0)
    }

    @Test func savingARenameOfAnExistingProjectRefreshesTheList() throws {
        var notified = 0
        let (model, container) = try makeModel(onChange: { notified += 1 })
        let project = try makeProject("Cola", in: model)
        var draft = model.draft(for: project)
        draft.name = "Soda"
        #expect(model.save(draft))
        #expect(model.projects.map(\.name) == ["Soda"])
        #expect(notified == 2)   // create + rename
        _ = container
    }

    @Test func savingADraftWithABlankNameFailsAndChangesNothing() throws {
        let (model, container) = try makeModel()
        var draft = model.newDraft()
        draft.name = " "
        #expect(!model.save(draft))
        #expect(model.projects.isEmpty)
        _ = container
    }

    /// Every change the widget shows reloads its timelines: logging, undo, the required-fields
    /// sheet, history deletes, back-fills, a closed entry sheet, the project list and its order.
    @Test func everyChangeTheWidgetShowsReloadsIt() throws {
        var reloads = 0
        let (model, container) = try makeModel(onWidgetChange: { reloads += 1 })
        var expected = 0
        func changed(_ what: Comment) {
            expected += 1
            #expect(reloads == expected, what)
        }

        let project = try makeProject("Cola", in: model); changed("project created")
        let other = try makeProject("Soda", in: model); changed("project created")
        model.tap(project); changed("tap")
        model.undo(); changed("undo")
        model.tap(project); changed("tap")
        let entry = try #require(model.toast?.entry)
        model.entryChanged(); changed("entry sheet closed")
        model.delete(entry); changed("history delete")
        _ = model.logPast(project, on: LocalDay.today().adding(days: -1)); changed("back-fill")
        model.move(other, onto: project); changed("reorder")

        let required = try makeProject("Pain", in: model); changed("project created")
        let field = try ProjectService(context: container.mainContext).addField(to: required, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(required)
        #expect(reloads == expected, "asking for required fields changes nothing")
        let logged = try EntryService(context: container.mainContext).log(required, on: nil, values: [field.id: .number(3)])
        model.completeRequired(logged); changed("required fields completed")

        #expect(model.setArchived(project, true)); changed("archive")
        #expect(model.delete(other)); changed("project deleted")
    }

    /// The widget's link asks for required fields only for an active project that still has
    /// them; otherwise nothing is presented and `pendingRequired` stays nil.
    @Test func widgetLogLinkAsksForRequiredFieldsOnlyWhenStillNeeded() throws {
        let (model, container) = try makeModel()
        let pain = try makeProject("Pain", in: model)
        let field = try ProjectService(context: container.mainContext).addField(to: pain, name: "Level", type: .rating)
        field.isRequired = true
        let target = try #require(model.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)))
        #expect(model.askForRequiredFields(target))
        #expect(model.pendingRequired === pain)
        #expect(pain.entries?.isEmpty == true)
        model.pendingRequired = nil

        let cola = try makeProject("Cola", in: model)
        #expect(model.requiredFieldsTarget(for: LogLink.url(projectID: cola.id)) == nil)
        #expect(model.requiredFieldsTarget(for: URL(string: "https://example.com")!) == nil)

        #expect(model.setArchived(pain, true))
        #expect(model.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)) == nil)
        #expect(model.askForRequiredFields(pain) == false, "re-checked when presenting")
        #expect(model.pendingRequired == nil)
        #expect(cola.entries?.isEmpty == true)
    }
}
