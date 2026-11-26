import EventLogCore
import SwiftUI

/// Archived projects (restore or delete) and the app version.
struct SettingsView: View {
    let model: HomeModel

    @State private var archived: [Project] = []
    @State private var projectToDelete: Project?

    var body: some View {
        List {
            Section {
                if archived.isEmpty {
                    Text("No archived projects")
                        .foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.tile)
                        .accessibilityIdentifier("archived-empty")
                }
                ForEach(archived) { project in
                    ArchivedRow(project: project) { restore(project) }
                        .listRowBackground(Theme.tile)
                        .swipeActions {
                            Button("Delete", role: .destructive) { projectToDelete = project }
                        }
                }
            } header: {
                Text("Archived projects")
            } footer: {
                if !archived.isEmpty { Text("Archived projects keep their entries. Swipe left to delete one permanently.") }
            }
            Section("About") {
                LabeledContent("Name", value: Self.appName)
                    .listRowBackground(Theme.tile)
                LabeledContent("Version", value: Self.versionText)
                    .listRowBackground(Theme.tile)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .projectDeleteAlert($projectToDelete) { project in
            if model.delete(project) { reload() }
        }
        .saveFailedAlert(model)
        .onAppear(perform: reload)
    }

    private func reload() { archived = model.archivedProjects() }

    private func restore(_ project: Project) {
        if model.setArchived(project, false) { reload() }
    }

    /// The bundle's localized display name (from InfoPlist.xcstrings), not a hard-coded string.
    private static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "?"
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

private struct ArchivedRow: View {
    let project: Project
    let onRestore: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            HStack(spacing: 10) {
                Circle().fill(Theme.projectColor(project.colorIndex)).frame(width: 8, height: 8)
                Text(verbatim: project.name).foregroundStyle(Theme.textPrimary)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Button("Restore", action: onRestore)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("restore-\(project.name)")
        }
        .frame(minHeight: 44)
    }
}
