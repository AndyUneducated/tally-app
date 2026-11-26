import EventLogCore
import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit

struct LoggedToast {
    let entry: Entry
    let projectName: String
}

@MainActor @Observable
final class HomeModel {
    private(set) var projects: [Project] = []
    private(set) var today = LocalDay.today()
    var toast: LoggedToast?
    /// Non-nil while the required-fields sheet should be showing for this project.
    var pendingRequired: Project?
    /// True after a failed store operation; the UI shows an alert and clears it.
    var saveFailed = false

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let projectService: ProjectService
    @ObservationIgnored private let entryService: EntryService
    @ObservationIgnored private let toastDuration: Duration
    @ObservationIgnored private let projectListDidChange: () -> Void
    @ObservationIgnored private let beforeWrite: () throws -> Void
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    /// - Parameter projectListDidChange: told after every create, rename, archive or delete; the
    ///   default re-registers project names with Siri.
    /// - Parameter beforeWrite: runs before each write the detail and Settings pages start
    ///   (archive, restore, delete, back-fill); a throw counts as a failed save. Tests use it to
    ///   force a failure.
    init(
        context: ModelContext,
        toastDuration: Duration = .seconds(5),
        projectListDidChange: @escaping () -> Void = { EventLogShortcuts.updateAppShortcutParameters() },
        beforeWrite: @escaping () throws -> Void = {}
    ) {
        self.context = context
        projectService = ProjectService(context: context)
        entryService = EntryService(context: context)
        self.toastDuration = toastDuration
        self.projectListDidChange = projectListDidChange
        self.beforeWrite = beforeWrite
        reload()
    }

    func reload() {
        today = LocalDay.today()
        do { projects = try projectService.activeProjects() } catch { saveFailed = true }
    }

    /// The one place that must run after the project list changes (create, rename, archive,
    /// delete): refreshes the grid and the names Siri knows. Editors call this too.
    func projectListChanged() {
        reload()
        projectListDidChange()
    }

    func summary(for project: Project) -> ProjectSummary {
        ProjectSummary(project: project, today: today)
    }

    func tap(_ project: Project) {
        guard entryService.requiredFields(of: project).isEmpty else {
            pendingRequired = project
            return
        }
        do {
            let entry = try entryService.logNow(project)
            show(LoggedToast(entry: entry, projectName: project.name))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            reload()
        } catch {
            saveFailed = true
        }
    }

    /// The required-fields sheet created `entry`: closes the sheet and shows the same toast as a one-tap log.
    func completeRequired(_ entry: Entry) {
        pendingRequired = nil
        show(LoggedToast(entry: entry, projectName: entry.project?.name ?? ""))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        reload()
    }

    func undo() {
        guard let toast else { return }
        do { try entryService.delete(toast.entry) } catch { saveFailed = true }
        dismissToast()
        reload()
    }

    func dismissToast() {
        dismissTask?.cancel()
        dismissTask = nil
        toast = nil
    }

    @discardableResult
    func createProject(name: String) -> Project? {
        let project = try? projectService.createProject(name: name)
        if project == nil { saveFailed = true }
        projectListChanged()
        return project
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
        do { try beforeWrite(); try projectService.setArchived(project, archived) } catch { done = false; saveFailed = true }
        projectListChanged()
        return done
    }

    /// Deletes the project and all its entries for good.
    @discardableResult
    func delete(_ project: Project) -> Bool {
        var done = true
        do { try beforeWrite(); try projectService.delete(project) } catch { done = false; saveFailed = true }
        projectListChanged()
        return done
    }

    /// Deletes one history entry (the detail page's swipe action).
    func delete(_ entry: Entry) {
        do { try beforeWrite(); try entryService.delete(entry) } catch { saveFailed = true }
        reload()
    }

    func hasRequiredFields(_ project: Project) -> Bool {
        !entryService.requiredFields(of: project).isEmpty
    }

    /// Back-fills an entry on `day` and returns it so the caller can open its sheet.
    func logPast(_ project: Project, on day: LocalDay) -> Entry? {
        var entry: Entry?
        do { try beforeWrite(); entry = try entryService.logPast(project, on: day) } catch { saveFailed = true }
        reload()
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
    }

    // MARK: - Private

    /// A new toast replaces the old one and restarts the timer.
    private func show(_ new: LoggedToast) {
        dismissTask?.cancel()
        toast = new
        let duration = toastDuration
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}

extension View {
    /// The "Couldn't save" alert for `HomeModel.saveFailed`. Exactly one screen should present
    /// it: the home screen passes `isActive: false` while a detail or Settings page covers it,
    /// and those pages attach their own. "OK" clears the flag, so it shows once.
    func saveFailedAlert(_ model: HomeModel, isActive: Bool = true) -> some View {
        alert("Couldn't save", isPresented: Binding(
            get: { isActive && model.saveFailed },
            set: { if !$0 { model.saveFailed = false } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
    }
}
