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

/// The detail tray after a log: the entry, what the tray offers for it, and its mode and timer.
struct LoggedTray: Identifiable {
    let id: UUID
    let entry: Entry
    let plan: TrayPlan
    var lifecycle: TrayLifecycle
}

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
    @ObservationIgnored private let projectService: ProjectService
    @ObservationIgnored private let entryService: EntryService
    /// Multiplies the tray's timeouts; tests shorten them.
    @ObservationIgnored private let trayTimeScale: Double
    @ObservationIgnored private let projectListDidChange: () -> Void
    @ObservationIgnored private let widgetsDidChange: () -> Void
    /// The advanced switches (spec 7.2) and the overdue reminders they drive.
    @ObservationIgnored let advanced: AdvancedSettingsModel
    @ObservationIgnored let reminders: ReminderSync
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    /// A value was written in the open tray: the widget is reloaded once, when it closes.
    @ObservationIgnored private var trayWroteValues = false
    /// A box in the tray has the keyboard: the tray never closes by itself meanwhile.
    @ObservationIgnored private var trayIsTyping = false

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
    private func dataChanged() {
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

    /// Deletes the tray's entry with everything filled in it, and closes the tray. If the store
    /// refuses, the tray stays (so the alert shows over it and Undo can be tried again).
    func undo() {
        guard let tray else { return }
        do {
            try entryService.delete(tray.entry)
        } catch {
            saveFailed = true
            return
        }
        closeTray()
        reload()
        dataChanged()
    }

    /// Closes the tray, whichever way (timer, Done, dragged down, a page or sheet taking over).
    /// Values written in it are already saved; the widget learns of them now, once.
    func dismissTray() {
        guard tray != nil else { return }
        let wrote = trayWroteValues
        closeTray()
        if wrote {
            reload()
            dataChanged()
        }
    }

    /// The tray was touched without writing anything (a drag, revealing a control): it stays.
    func trayTouched() {
        tray?.lifecycle.touched()
        restartTrayTimer()
    }

    /// A value was saved from the tray: the tiles refresh, and the collapsed tray stays for the
    /// shorter wait from now.
    func trayValueCommitted() {
        guard tray != nil else { return }
        trayWroteValues = true
        tray?.lifecycle.valueCommitted()
        reload()
        restartTrayTimer()
    }

    /// A box in the tray took or gave up the keyboard. While typing the tray never closes by
    /// itself; afterwards it follows its lifecycle (a value typed restarts the shorter wait).
    /// Taking the keyboard counts as a touch only before any value was written: the keyboard
    /// can hide and show again while the sheet changes height, and that must not undo the wait
    /// a typed value started.
    func trayTyping(_ typing: Bool) {
        guard tray != nil, typing != trayIsTyping else { return }
        trayIsTyping = typing
        if typing, !trayWroteValues { tray?.lifecycle.touched() }
        restartTrayTimer()
    }

    /// The expanded tray moved its entry to another day: the widget shows the latest log, so it
    /// learns of this at once.
    func trayDateMoved() {
        guard tray != nil else { return }
        trayWroteValues = true
        reload()
        dataChanged()
    }

    /// The app is leaving the foreground with the tray up: values written there reach the widget
    /// now rather than when the tray closes, which may be much later.
    func trayFlushToWidgets() {
        guard tray != nil, trayWroteValues else { return }
        trayWroteValues = false
        widgetsDidChange()
    }

    /// Shows every field; the tray stays until closed.
    func expandTray() {
        tray?.lifecycle.expand()
        restartTrayTimer()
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

    /// Deletes the project and all its entries for good.
    @discardableResult
    func delete(_ project: Project) -> Bool {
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

    /// The project a widget's log link (`since://log?project=…`) should ask required fields for:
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

    /// Drag-to-reorder: puts `moved` where `target` is.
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

    // MARK: - Private

    /// A new tray replaces the old one and starts its own timer. The old tray's values are saved,
    /// and the caller reloads the widget for the new entry anyway.
    private func showTray(for entry: Entry) {
        let fields = entry.project.map { projectService.activeFields(of: $0) } ?? []
        let plan = TrayPlan(activeFields: fields.map { TrayFieldInfo(id: $0.id, isRequired: $0.isRequired) })
        closeTray()
        tray = LoggedTray(id: entry.id, entry: entry, plan: plan, lifecycle: TrayLifecycle(plan: plan))
        restartTrayTimer()
    }

    private func closeTray() {
        dismissTask?.cancel()
        dismissTask = nil
        tray = nil
        trayWroteValues = false
        trayIsTyping = false
    }

    /// (Re)starts the auto-dismiss wait the lifecycle asks for; none while typing or when it says never.
    private func restartTrayTimer() {
        dismissTask?.cancel()
        dismissTask = nil
        guard !trayIsTyping, let tray, let wait = tray.lifecycle.autoDismissAfter else { return }
        let id = tray.id
        let scaled = wait * trayTimeScale
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: scaled)
            guard !Task.isCancelled, let self, self.tray?.id == id else { return }
            self.dismissTray()
        }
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
