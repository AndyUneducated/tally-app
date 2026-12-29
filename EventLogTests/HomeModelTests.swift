import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

@MainActor
struct HomeModelTests {
    private func makeModel(
        trayTimeScale: Double = 1, onChange: @escaping () -> Void = {},
        onWidgetChange: @escaping () -> Void = {}
    ) throws -> (HomeModel, ModelContainer) {
        let container = try Store.container(inMemory: true)
        let model = HomeModel(context: container.mainContext, trayTimeScale: trayTimeScale,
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

    /// VoiceOver and Switch Control need longer than a few seconds to reach Undo.
    @Test func trayStaysUnderAssistiveNavigation() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.01)   // 6 s -> 60 ms
        model.assistiveNavigation = { true }
        model.tap(try makeProject("Cola", in: model))
        try await Task.sleep(for: .milliseconds(400))
        #expect(model.tray != nil)
        model.assistiveNavigation = { false }
        model.restartTrayTimer()
        #expect(try await eventually { model.tray == nil })
        withExtendedLifetime(container) {}
    }

    @Test func tapLogsOneEntryAndShowsTheTray() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        #expect(project.entries?.count == 1)
        let tray = try #require(model.tray)
        #expect(tray.entry.project === project)
        #expect(tray.plan.isStrip, "no fields: only the title row")
        #expect(tray.lifecycle.mode == .strip)
        #expect(model.summary(for: project).todayCount == 1)
        _ = container
    }

    @Test func undoDeletesTheEntryAndClosesTheTray() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        model.undo()
        #expect(project.entries?.isEmpty == true)
        #expect(model.tray == nil)
        _ = container
    }

    @Test func secondTapReplacesTheTrayAndUndoRemovesOnlyTheLatest() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        let first = try #require(model.tray).entry
        model.tap(project)
        #expect(model.tray?.entry !== first)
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
        #expect(model.tray == nil)
    }

    @Test func completingRequiredFieldsClosesTheSheetAndShowsTheTray() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Pain", in: model)
        let field = try ProjectService(context: container.mainContext).addField(to: project, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(project)
        let entry = try EntryService(context: container.mainContext).log(project, on: nil, values: [field.id: .number(3)])
        model.completeRequired(entry)
        #expect(model.pendingRequired == nil)
        #expect(model.tray?.entry === entry)
        #expect(model.summary(for: project).todayCount == 1)
    }

    @Test func trayDismissesItselfAfterItsTimeout() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.01)   // 6 s -> 60 ms
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        #expect(model.tray != nil)
        #expect(try await eventually { model.tray == nil })
        #expect(project.entries?.count == 1)
        _ = container
    }

    /// Margins of a whole second either side, so a loaded machine cannot flip the result: the
    /// check runs 4 s after the first tap (its 3 s timer would have fired) and 2 s after the
    /// second (whose timer fires at 3 s).
    @Test func newTrayRestartsTheTimer() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.5)   // 6 s -> 3 s
        let project = try makeProject("Cola", in: model)
        let clock = ContinuousClock()
        let firstTap = clock.now
        model.tap(project)
        try await Task.sleep(for: .seconds(2))
        model.tap(project)
        let secondTap = clock.now
        try await Task.sleep(until: firstTap + .seconds(4))
        let stillShowing = model.tray != nil
        if clock.now - secondTap < .seconds(3) {   // only meaningful while the second timer cannot have fired
            #expect(stillShowing, "the first tap's timer must not dismiss the second tray")
        }
        #expect(try await eventually { model.tray == nil })
        _ = container
    }

    /// Touching the tray stops its timer; a value written afterwards starts the shorter one.
    @Test func touchingTheTrayKeepsItUntilAValueIsWritten() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.02)   // 6 s -> 120 ms, 4 s -> 80 ms
        let project = try makeProject("Headache", in: model)
        _ = try ProjectService(context: container.mainContext).addField(to: project, name: "Took medicine", type: .boolean)
        model.tap(project)
        model.trayTouched()
        try await Task.sleep(for: .milliseconds(400))
        #expect(model.tray != nil, "touched: no timer")
        model.trayValueCommitted()
        #expect(model.tray?.lifecycle.autoDismissAfter == .seconds(4))
        #expect(try await eventually { model.tray == nil })
    }

    /// Rule 1: any touch on the collapsed tray (a drag, a press) stops the timer outright.
    @Test func aTouchedTrayOutlastsItsTimeout() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.02)   // 6 s -> 120 ms
        let project = try makeProject("Cola", in: model)
        model.tap(project)
        model.trayTouched()
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.tray != nil)
        #expect(model.tray?.lifecycle.autoDismissAfter == nil)
        _ = container
    }

    /// Review focus 2: while a box in the tray has the keyboard, values typed never let it close.
    @Test func typingInTheTrayKeepsItOpen() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.02)
        let project = try makeProject("Fever", in: model)
        _ = try ProjectService(context: container.mainContext).addField(to: project, name: "Temperature", type: .number)
        model.tap(project)
        model.trayTyping(true)
        model.trayValueCommitted()   // a keystroke
        try await Task.sleep(for: .milliseconds(400))
        #expect(model.tray != nil, "no timer while typing")
        model.trayTyping(false)
        model.trayTyping(true)    // the keyboard hides and shows again while the sheet resizes
        model.trayTyping(false)
        #expect(try await eventually { model.tray == nil }, "the shorter wait once the keyboard is gone")
    }

    /// The expanded tray never closes by itself.
    @Test func anExpandedTrayStays() async throws {
        let (model, container) = try makeModel(trayTimeScale: 0.01)
        let project = try makeProject("Headache", in: model)
        _ = try ProjectService(context: container.mainContext).addField(to: project, name: "Took medicine", type: .boolean)
        model.tap(project)
        model.expandTray()
        model.trayValueCommitted()
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.tray?.lifecycle.mode == .expanded)
        model.dismissTray()
        #expect(model.tray == nil)
    }

    /// Review focus 1: a tap on another tile while the tray is open replaces it. The first
    /// entry keeps what was filled in, nothing is logged twice, and the new tray is the new
    /// project's.
    @Test func tappingAnotherTileReplacesTheTrayAndKeepsTheFirstEntrysValues() throws {
        let (model, container) = try makeModel()
        let services = ProjectService(context: container.mainContext)
        let headache = try makeProject("Headache", in: model)
        let medicine = try services.addField(to: headache, name: "Took medicine", type: .boolean)
        let cola = try makeProject("Cola", in: model)
        let size = try services.addField(to: cola, name: "Size", type: .count)
        _ = try services.addField(to: cola, name: "Notes", type: .text)

        model.tap(headache)
        let first = try #require(model.tray)
        #expect(first.plan.quickFieldID == medicine.id)
        #expect(!first.plan.showsAllLink, "one field: no link")
        try EntryService(context: container.mainContext).setValue(.bool(true), for: medicine, in: first.entry)
        model.trayValueCommitted()

        model.tap(cola)
        let second = try #require(model.tray)
        #expect(second.id != first.id)
        #expect(second.entry.project === cola)
        #expect(second.plan.quickFieldID == size.id)
        #expect(second.plan.totalFields == 2 && second.plan.showsAllLink)
        #expect(second.lifecycle.mode == .collapsed)

        let fresh = ModelContext(container)
        #expect(try fresh.fetchCount(FetchDescriptor<Entry>()) == 2)
        let values = try fresh.fetch(FetchDescriptor<FieldValue>())
        #expect(values.count == 1)
        #expect(values.first?.bool == true)
        #expect(values.first?.entry?.id == first.entry.id)
    }

    /// Review focus 3: Undo after details were filled removes the entry and all its values.
    @Test func undoAfterFillingDetailsLeavesNoValuesBehind() throws {
        let (model, container) = try makeModel()
        let services = ProjectService(context: container.mainContext)
        let project = try makeProject("Headache", in: model)
        let medicine = try services.addField(to: project, name: "Took medicine", type: .boolean)
        let pain = try services.addField(to: project, name: "Pain", type: .rating)
        model.tap(project)
        let tray = try #require(model.tray)
        let entries = EntryService(context: container.mainContext)
        try entries.setValue(.bool(false), for: medicine, in: tray.entry)
        try entries.setValue(.number(4), for: pain, in: tray.entry)
        model.trayValueCommitted()
        model.undo()

        #expect(model.tray == nil)
        let fresh = ModelContext(container)
        #expect(try fresh.fetchCount(FetchDescriptor<Entry>()) == 0)
        #expect(try fresh.fetchCount(FetchDescriptor<FieldValue>()) == 0)
        #expect(try fresh.fetchCount(FetchDescriptor<FieldDefinition>()) == 2, "the fields themselves stay")
    }

    /// Review focus 4: when every active field is required, the tray after the required-fields
    /// sheet offers no field of its own, only "All n details".
    @Test func allRequiredProjectsTrayHasOnlyTheAllLink() throws {
        let (model, container) = try makeModel()
        let project = try makeProject("Pain", in: model)
        let field = try ProjectService(context: container.mainContext).addField(to: project, name: "Level", type: .rating)
        field.isRequired = true
        model.tap(project)
        let entry = try EntryService(context: container.mainContext).log(project, on: nil, values: [field.id: .number(3)])
        model.completeRequired(entry)
        let tray = try #require(model.tray)
        #expect(tray.plan.quickFieldID == nil)
        #expect(tray.plan.showsAllLink)
        #expect(tray.plan.totalFields == 1)
        #expect(tray.lifecycle.mode == .collapsed)
        #expect(model.pendingRequired == nil)
    }

    /// Review focus 5: the widget's link (or a tile with required fields) while the tray is open
    /// closes the tray first; going to a detail page closes it and leaves no `pendingRequired`.
    @Test func widgetLinkOrDetailPageClosesTheTray() throws {
        let (model, container) = try makeModel()
        let cola = try makeProject("Cola", in: model)
        let pain = try makeProject("Pain", in: model)
        let field = try ProjectService(context: container.mainContext).addField(to: pain, name: "Level", type: .rating)
        field.isRequired = true

        model.tap(cola)
        #expect(model.tray != nil)
        let target = try #require(model.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)))
        #expect(model.askForRequiredFields(target))
        #expect(model.tray == nil, "one sheet at a time")
        #expect(model.pendingRequired === pain)
        model.pendingRequired = nil   // the sheet was cancelled

        model.tap(cola)
        model.tap(pain)   // a tile with required fields tapped under the tray
        #expect(model.tray == nil)
        #expect(model.pendingRequired === pain)
        model.pendingRequired = nil

        model.tap(cola)
        model.dismissTray()   // what the home screen does when a detail page or Settings opens
        #expect(model.tray == nil)
        #expect(model.pendingRequired == nil)
        #expect(cola.entries?.count == 3)
        #expect(pain.entries?.isEmpty == true)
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

    @Test func reorderToAListOfIDsPersistsAndKeepsUnlistedProjectsAfter() throws {
        var notified = 0
        let (model, container) = try makeModel(onWidgetChange: { notified += 1 })
        let a = try makeProject("A", in: model)
        let b = try makeProject("B", in: model)
        let c = try makeProject("C", in: model)
        let before = notified
        model.reorder(to: [c.id, a.id, b.id])
        #expect(model.projects.map(\.name) == ["C", "A", "B"])
        #expect(notified == before + 1, "the widget shows the first project")
        // Saved: a second model on the same store reads the same order.
        let again = HomeModel(context: container.mainContext)
        again.reload()
        #expect(again.projects.map(\.name) == ["C", "A", "B"])
        // The same order again writes nothing; an unknown id is ignored; an unlisted project stays, last.
        model.reorder(to: [c.id, a.id, b.id])
        #expect(notified == before + 1)
        model.reorder(to: [b.id, UUID(), c.id])
        #expect(model.projects.map(\.name) == ["B", "C", "A"])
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
        let entry = try #require(model.tray?.entry)
        model.dismissTray()
        #expect(reloads == expected, "a tray closed with nothing written changes nothing")
        model.tap(project); changed("tap")
        model.trayValueCommitted()
        #expect(reloads == expected, "not on every value")
        model.dismissTray(); changed("tray closed after values were written")
        model.tap(project); changed("tap")
        model.trayValueCommitted()
        model.trayFlushToWidgets(); changed("app left the foreground with values written in the tray")
        model.trayFlushToWidgets()
        #expect(reloads == expected, "nothing new to tell")
        model.trayDateMoved(); changed("entry moved to another day in the tray")
        model.dismissTray(); changed("tray closed after the move")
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
