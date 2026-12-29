#if DEBUG
@_spi(Testing) import EventLogCore
#else
import EventLogCore
#endif
import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

@MainActor @Observable
final class HomeModel {
    private(set) var projects: [Project] = []
    private(set) var today = LocalDay.today()
    /// The detail tray for the latest log; nil when it is closed.
    var tray: LoggedTray?
    /// The collapsed tray's (or strip's) height, as last measured: the grid keeps that much room
    /// at its bottom while a tray is up, and a replacing tray starts at it.
    var trayHeight: CGFloat = 0
    /// Non-nil while the required-fields sheet should be showing for this project.
    var pendingRequired: Project?
    /// True after a failed store operation; the UI shows an alert and clears it.
    var saveFailed = false

    /// Also read by `DataTransfer` (export and import).
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let projectService: ProjectService
    @ObservationIgnored let entryService: EntryService
    /// Multiplies the tray's timeouts; tests shorten them.
    @ObservationIgnored let trayTimeScale: Double
    @ObservationIgnored private let projectListDidChange: () -> Void
    @ObservationIgnored let widgetsDidChange: () -> Void
    /// Set by `AppSession` for a store that is a file: the app's own backups, and going back to one.
    @ObservationIgnored var backups: BackupStore?
    @ObservationIgnored var restoreBackup: (Backup) -> Void = { _ in }
    /// The advanced switches (spec 7.2) and the overdue reminders they drive.
    @ObservationIgnored let advanced: AdvancedSettingsModel
    @ObservationIgnored let reminders: ReminderSync
    @ObservationIgnored var dismissTask: Task<Void, Never>?
    /// A value was written in the open tray: the widget is reloaded once, when it closes.
    @ObservationIgnored var trayWroteValues = false
    /// A box in the tray has the keyboard: the tray never closes by itself meanwhile.
    @ObservationIgnored var trayIsTyping = false
    /// VoiceOver or Switch Control is moving through the screen; tests replace it.
    @ObservationIgnored var assistiveNavigation: () -> Bool = {
        UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    }

    #if DEBUG
    /// - Parameter projectListDidChange: told after every create, rename, archive or delete; the
    ///   default re-registers project names with Siri.
    /// - Parameter widgetsDidChange: told after every change a widget shows (entries, the project
    ///   list, its order); the default reloads the widget timelines.
    /// - Parameter save: tests only (debug builds only): stands in for `ModelContext.save()` in the
    ///   services, so a refused save can be simulated. nil means the real save.
    convenience init(
        context: ModelContext,
        trayTimeScale: Double = 1,
        projectListDidChange: @escaping () -> Void = { EventLogShortcuts.updateAppShortcutParameters() },
        widgetsDidChange: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() },
        save: ((ModelContext) throws -> Void)? = nil,
        advanced: AdvancedSettingsModel = AdvancedSettingsModel(),
        notifications: NotificationScheduling = ReminderSync.defaultScheduler()
    ) {
        self.init(
            context: context,
            projectService: save.map { ProjectService(context: context, save: $0) } ?? ProjectService(context: context),
            entryService: save.map { EntryService(context: context, save: $0) } ?? EntryService(context: context),
            trayTimeScale: trayTimeScale, projectListDidChange: projectListDidChange, widgetsDidChange: widgetsDidChange,
            advanced: advanced, notifications: notifications)
    }
    #else
    /// - Parameter projectListDidChange: told after every create, rename, archive or delete; the
    ///   default re-registers project names with Siri.
    /// - Parameter widgetsDidChange: told after every change a widget shows (entries, the project
    ///   list, its order); the default reloads the widget timelines.
    convenience init(
        context: ModelContext,
        trayTimeScale: Double = 1,
        projectListDidChange: @escaping () -> Void = { EventLogShortcuts.updateAppShortcutParameters() },
        widgetsDidChange: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() },
        advanced: AdvancedSettingsModel = AdvancedSettingsModel(),
        notifications: NotificationScheduling = ReminderSync.defaultScheduler()
    ) {
        self.init(
            context: context, projectService: ProjectService(context: context), entryService: EntryService(context: context),
            trayTimeScale: trayTimeScale, projectListDidChange: projectListDidChange, widgetsDidChange: widgetsDidChange,
            advanced: advanced, notifications: notifications)
    }
    #endif

    private init(
        context: ModelContext, projectService: ProjectService, entryService: EntryService,
        trayTimeScale: Double, projectListDidChange: @escaping () -> Void, widgetsDidChange: @escaping () -> Void,
        advanced: AdvancedSettingsModel, notifications: NotificationScheduling
    ) {
        self.context = context
        self.projectService = projectService
        self.entryService = entryService
        self.trayTimeScale = trayTimeScale
        self.projectListDidChange = projectListDidChange
        self.widgetsDidChange = widgetsDidChange
        self.advanced = advanced
        reminders = ReminderSync(context: context, scheduler: notifications, features: { advanced.features })
        reload()
        advanced.didChange = { [weak self] in self?.reminders.sync() }
        reminders.sync()
    }

    /// Entries or projects changed: the widget and the overdue reminders follow.
    func dataChanged() {
        widgetsDidChange()
        reminders.sync()
    }

    /// Re-reads the day and the project list. Also runs on a new day or a clock change.
    func reload() {
        today = LocalDay.today()
        do { projects = try projectService.activeProjects() } catch { saveFailed = true }
    }

    /// The one place that must run after the project list changes (create, rename, archive,
    /// delete): refreshes the grid, the names Siri knows and the widget. Editors call this too.
    func projectListChanged() {
        reload()
        projectListDidChange()
        dataChanged()
    }

    /// An entry sheet closed: its values or day may have changed.
    func entryChanged() {
        reload()
        dataChanged()
    }

    func summary(for project: Project) -> ProjectSummary {
        ProjectSummary(project: project, today: today)
    }

    /// Logs a project without required fields and shows its tray (replacing any open one; what
    /// was filled there is already saved). A project with required fields asks for them instead.
    func tap(_ project: Project) {
        guard entryService.requiredFields(of: project).isEmpty else {
            dismissTray()
            pendingRequired = project
            return
        }
        do {
            let entry = try entryService.logNow(project)
            showTray(for: entry)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            reload()
            dataChanged()
        } catch {
            saveFailed = true
        }
    }

    /// The required-fields sheet created `entry`: closes the sheet and shows the same tray as a one-tap log.
    func completeRequired(_ entry: Entry) {
        pendingRequired = nil
        showTray(for: entry)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        reload()
        dataChanged()
    }

    /// An empty draft for the new-project editor, with the color a new project would get.
    func newDraft() -> ProjectDraft {
        ProjectDraft(suggestedColorIndex: (try? projectService.suggestedColorIndex()) ?? 0)
    }

    func draft(for project: Project) -> ProjectDraft {
        ProjectDraft(project: project, service: projectService)
    }

    /// Writes the editor's draft (creating the project or updating it) and refreshes the grid and
    /// Siri's project names. False if the store refused; the editor stays open and says so.
    @discardableResult
    func save(_ draft: ProjectDraft) -> Bool {
        let saved = (try? draft.apply(in: context)) != nil
        projectListChanged()
        return saved
    }

    func archivedProjects() -> [Project] {
        (try? projectService.archivedProjects()) ?? []
    }

    /// Archives or restores a project. False if the store refused (the UI shows its alert).
    @discardableResult
    func setArchived(_ project: Project, _ archived: Bool) -> Bool {
        var done = true
        do { try projectService.setArchived(project, archived) } catch { done = false; saveFailed = true }
        projectListChanged()
        return done
    }

    /// Deletes the project and all its entries. A backup is made first; a full disk must not stop
    /// someone from deleting, so one that fails does not either.
    @discardableResult
    func delete(_ project: Project) -> Bool {
        _ = try? backups?.make(.delete)
        var done = true
        do { try projectService.delete(project) } catch { done = false; saveFailed = true }
        projectListChanged()
        return done
    }

    /// Deletes one history entry (the detail page's swipe action).
    func delete(_ entry: Entry) {
        do { try entryService.delete(entry) } catch { saveFailed = true }
        reload()
        dataChanged()
    }

    /// The project a widget's log link (`tally://log?project=…`) should ask required fields for:
    /// active and still with required fields. nil means the link does nothing, so the caller
    /// must not close any page for it.
    func requiredFieldsTarget(for url: URL) -> Project? {
        try? entryService.requiredFieldsTarget(for: url)
    }

    /// Presents the required-fields sheet for `project`, if it still needs details and is still
    /// active (checked again: time may have passed). Never leaves `pendingRequired` set otherwise.
    /// True when the sheet was asked for.
    @discardableResult
    func askForRequiredFields(_ project: Project) -> Bool {
        guard !project.isDeleted, !project.isArchived, hasRequiredFields(project) else { return false }
        dismissTray()
        pendingRequired = project
        return true
    }

    func hasRequiredFields(_ project: Project) -> Bool {
        !entryService.requiredFields(of: project).isEmpty
    }

    /// Back-fills an entry on `day` and returns it so the caller can open its sheet.
    func logPast(_ project: Project, on day: LocalDay) -> Entry? {
        var entry: Entry?
        do { entry = try entryService.logPast(project, on: day) } catch { saveFailed = true }
        reload()
        dataChanged()
        return entry
    }

    /// VoiceOver's "Move earlier" and "Move later": puts `moved` where `target` is.
    func move(_ moved: Project, onto target: Project) {
        guard moved.id != target.id,
              let from = projects.firstIndex(where: { $0.id == moved.id }),
              let to = projects.firstIndex(where: { $0.id == target.id }) else { return }
        var reordered = projects
        reordered.insert(reordered.remove(at: from), at: to)
        do { try projectService.reorder(reordered) } catch { saveFailed = true }
        reload()
        dataChanged()   // the widget shows the first project
    }

    /// Touch and hold reordering: the projects in the order of `ids` (any not listed keep their
    /// order, after those).
    func reorder(to ids: [UUID]) {
        let byID = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = Set(ids)
        let reordered = ids.compactMap { byID[$0] } + projects.filter { !listed.contains($0.id) }
        guard reordered.map(\.id) != projects.map(\.id) else { return }
        do { try projectService.reorder(reordered) } catch { saveFailed = true }
        reload()
        dataChanged()   // the widget shows the first project
    }
}

extension View {
    /// The "Couldn't save" alert for `HomeModel.saveFailed`. Exactly one screen should present
    /// it: the home screen passes `isActive: false` while a detail or Settings page covers it,
    /// and those pages attach their own. "OK" clears the flag, so it shows once.
    func saveFailedAlert(_ model: HomeModel, isActive: Bool = true) -> some View {
        couldNotSaveAlert(isPresented: Binding(
            get: { isActive && model.saveFailed },
            set: { if !$0 { model.saveFailed = false } }))
    }

    /// "Couldn't save" with OK: a write the store refused.
    func couldNotSaveAlert(isPresented: Binding<Bool>) -> some View {
        alert("Couldn't save", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
    }
}

/// Closes the keyboard, whichever box has it.
@MainActor func endEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
