import EventLogCore
import SwiftUI

/// The project editor's per-project advanced options, inside "More". Only the options whose
/// global switch is on are here (`AdvancedFeatures.editorItems`); with every switch off there is
/// nothing at all. Notification permission is asked for only when "Remind me when overdue" is
/// turned on, never earlier.
struct ProjectAdvancedRows: View {
    @Binding var draft: ProjectDraft
    let model: HomeModel

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var notificationsDenied = false

    var body: some View {
        ForEach(model.advanced.features.editorItems(predictsNext: draft.predictsNext), id: \.self) { item in
            switch item {
            case .trackTime:
                AdvancedToggle(title: "Track time of day", note: "Show and edit the time of each entry.",
                               isOn: $draft.tracksTime, id: "editor-track-time")
            case .predictNext:
                AdvancedToggle(title: "Predict next time", note: "Show on the project page when it usually happens next.",
                               isOn: predictBinding, id: "editor-predict")
            case .remindWhenOverdue:
                AdvancedToggle(title: "Remind me when overdue",
                               note: notificationsDenied
                                   ? "Notifications are off for Tally. Turn them on in the Settings app."
                                   : "A notification at 9:00 once the usual gap has passed.",
                               isOn: remindBinding, id: "editor-remind")
                    // Checked every time the row shows, and again on the way back from Settings:
                    // a reminder that is on but can never arrive must say so.
                    .task(id: scenePhase) {
                        if draft.remindsWhenOverdue { notificationsDenied = await model.reminders.scheduler.isDenied() }
                    }
                if notificationsDenied {
                    Button("Open notification settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.textTarget)
                    .accessibilityIdentifier("editor-notification-settings")
                }
            }
        }
    }

    /// Turning the prediction off turns its reminder off too (the reminder row goes with it).
    private var predictBinding: Binding<Bool> {
        Binding(
            get: { draft.predictsNext },
            set: { on in
                draft.predictsNext = on
                if !on { draft.remindsWhenOverdue = false }
            })
    }

    private var remindBinding: Binding<Bool> {
        Binding(
            get: { draft.remindsWhenOverdue },
            set: { on in
                draft.remindsWhenOverdue = on
                guard on else { return notificationsDenied = false }
                Task { notificationsDenied = !(await model.reminders.scheduler.requestAuthorization()) }
            })
    }
}
