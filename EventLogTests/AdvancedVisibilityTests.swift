import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// Spec 2 "must never happen": no trace of an advanced feature while its switch is off. The
/// screens decide what to show only through `AdvancedFeatures`, so these assertions on the model
/// state the editor, the detail page, the statistics and Settings read are what the user sees.
@MainActor
struct AdvancedVisibilityTests {
    private func freshDefaults() -> UserDefaults {
        let name = "AdvancedVisibilityTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// A model over a store where one project has every advanced option on and a weekly history
    /// ending yesterday, so a prediction and a reminder would exist if allowed.
    private func setUp() throws -> (HomeModel, Project, RecordingNotificationScheduler, ModelContainer) {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let project = try ProjectService(context: context).createProject(name: "Haircut")
        project.tracksTime = true
        project.predictsNext = true
        project.remindsWhenOverdue = true
        let entries = EntryService(context: context)
        let today = LocalDay.today()
        for weeks in 0..<6 { _ = try entries.logPast(project, on: today.adding(days: -1 - 7 * weeks)) }
        try entries.logNow(project)
        try context.save()
        let scheduler = RecordingNotificationScheduler()
        let model = HomeModel(context: context, projectListDidChange: {}, widgetsDidChange: {},
                              advanced: AdvancedSettingsModel(defaults: freshDefaults()), notifications: scheduler)
        return (model, project, scheduler, container)
    }

    @Test func everySwitchStartsOff() {
        #expect(AdvancedSettingsModel(defaults: freshDefaults()).features == .off)
        #expect(AppEnvironment.isTesting, "tests never touch the real settings or notification center")
        #expect(AdvancedSettingsModel.appDefaults !== UserDefaults(suiteName: Store.appGroupID))
    }

    @Test func withTheSwitchesOffNothingAdvancedShowsAnywhere() async throws {
        let (model, project, scheduler, container) = try setUp()
        let features = model.advanced.features
        // Settings: no "Related projects" row.
        #expect(!features.showsRelatedProjectsPage)
        // Project editor's "More": no rows, even though this project has every option on.
        let draft = model.draft(for: project)
        #expect(features.editorItems(predictsNext: draft.predictsNext).isEmpty)
        // Detail page: no prediction card, history rows and the entry sheet show no time.
        #expect(!features.showsPrediction(predictsNext: project.predictsNext))
        #expect(!features.showsTime(tracksTime: project.tracksTime))
        // Statistics: no hour-of-day chart.
        let loader = StatisticsLoader()
        await loader.load(project, today: model.today, showsTime: features.showsTime(tracksTime: project.tracksTime))
        #expect(loader.statistics?.hours == nil)
        // No reminder pending, and permission was never asked for.
        #expect(scheduler.pending.isEmpty)
        #expect(scheduler.authorizationRequests == 0)
        _ = container
    }

    @Test func turningSwitchesOnShowsTheItemsAndOffHidesThemWithoutDeleting() async throws {
        let (model, project, scheduler, container) = try setUp()
        model.advanced.set(\.preciseTime, true)
        model.advanced.set(\.prediction, true)
        model.advanced.set(\.relatedProjects, true)
        let on = model.advanced.features
        #expect(on.editorItems(predictsNext: true) == [.trackTime, .predictNext, .remindWhenOverdue])
        #expect(on.showsPrediction(predictsNext: project.predictsNext))
        #expect(on.showsRelatedProjectsPage)
        let loader = StatisticsLoader()
        await loader.load(project, today: model.today, showsTime: on.showsTime(tracksTime: project.tracksTime))
        #expect(loader.statistics?.hours != nil)
        if case .estimate(let e) = loader.prediction { #expect(e.usualDays == 7) } else { Issue.record("no prediction") }
        #expect(scheduler.pending.map(\.projectID) == [project.id], "the switch re-plans the reminders")
        #expect(scheduler.authorizationRequests == 0, "turning the global switch on does not ask for permission")

        model.advanced.set(\.preciseTime, false)
        model.advanced.set(\.prediction, false)
        model.advanced.set(\.relatedProjects, false)
        #expect(model.advanced.features == .off)
        #expect(scheduler.pending.isEmpty, "switching prediction off cancels the reminder")
        // Nothing stored was deleted: entries keep their times, the project its options.
        #expect(project.tracksTime && project.predictsNext && project.remindsWhenOverdue)
        #expect(project.entries?.contains { $0.occurredAt != nil } == true)
        _ = container
    }

    @Test func archivingOrDeletingCancelsTheReminder() throws {
        let (model, project, scheduler, container) = try setUp()
        model.advanced.set(\.prediction, true)
        #expect(scheduler.pending.count == 1)
        model.setArchived(project, true)
        #expect(scheduler.pending.isEmpty)
        model.setArchived(project, false)
        #expect(scheduler.pending.count == 1)
        model.delete(project)
        #expect(scheduler.pending.isEmpty)
        _ = container
    }

    @Test func changingEntriesReplansTheReminder() throws {
        let (model, project, scheduler, container) = try setUp()
        model.advanced.set(\.prediction, true)
        let before = try #require(scheduler.pending.first?.fireDate)
        // Deleting today's entry makes yesterday the last day: the reminder moves a day earlier.
        let todays = try #require(project.entries?.first { $0.dayKey == model.today.key })
        model.delete(todays)
        let after = try #require(scheduler.pending.first?.fireDate)
        #expect(Calendar.current.dateComponents([.day], from: after, to: before).day == 1)
        _ = container
    }
}
