import EventLogCore
import Foundation
import UIKit

/// The detail tray after a log: the entry, what the tray offers for it, and its mode and timer.
struct LoggedTray: Identifiable {
    let id: UUID
    let entry: Entry
    let plan: TrayPlan
    var lifecycle: TrayLifecycle
}

/// The detail tray: undo, closing, and its auto-dismiss timer (see `TrayLifecycle`).
extension HomeModel {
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

    /// A new tray replaces the old one and starts its own timer. The old tray's values are saved,
    /// and the caller reloads the widget for the new entry anyway.
    func showTray(for entry: Entry) {
        let fields = entry.project.map { projectService.activeFields(of: $0) } ?? []
        let plan = TrayPlan(activeFields: fields.map { TrayFieldInfo(id: $0.id, isRequired: $0.isRequired) })
        closeTray()
        tray = LoggedTray(id: entry.id, entry: entry, plan: plan, lifecycle: TrayLifecycle(plan: plan))
        restartTrayTimer()
    }

    func closeTray() {
        dismissTask?.cancel()
        dismissTask = nil
        tray = nil
        trayWroteValues = false
        trayIsTyping = false
    }

    /// (Re)starts the auto-dismiss wait the lifecycle asks for; none while typing, when it says
    /// never, or under VoiceOver or Switch Control, which need more than a few seconds to reach Undo.
    func restartTrayTimer() {
        dismissTask?.cancel()
        dismissTask = nil
        guard !trayIsTyping, !assistiveNavigation(), let tray, let wait = tray.lifecycle.autoDismissAfter else { return }
        let id = tray.id
        let scaled = wait * trayTimeScale
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: scaled)
            guard !Task.isCancelled, let self, self.tray?.id == id else { return }
            self.dismissTray()
        }
    }
}
