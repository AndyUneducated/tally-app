import AppIntents
import EventLogCore
import SwiftUI

/// "Add to Siri": shows the phrase that logs this project (it needs the app's name), and opens the
/// Shortcuts app, where a shortcut named with any phrase, such as "log a headache", needs no app name.
struct AddToSiriSheet: View {
    let project: Project
    @Environment(\.dismiss) private var dismiss
    @State private var tipVisible = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Say this to Siri to log “\(project.name)” without touching your phone.")
                        .foregroundStyle(Theme.textSecondary)
                    SiriTipView(intent: LogEntryIntent(project: ProjectEntity(id: project.id, name: project.name)),
                                isVisible: $tipVisible)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Want a shorter phrase without the app's name?")
                            .font(.headline)
                        Text("In Shortcuts, add “Log entry” for “\(project.name)” to a new shortcut and name it with the phrase you like. Siri runs a shortcut by its name.")
                            .foregroundStyle(Theme.textSecondary)
                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)
                            .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Add to Siri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
