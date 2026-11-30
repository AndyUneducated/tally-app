import EventLogCore
import SwiftUI

/// Export and import, archived projects (restore or delete), the advanced switches and the app version.
struct SettingsView: View {
    let model: HomeModel

    @State private var archived: [Project] = []
    @State private var projectToDelete: Project?
    @State private var transfer = TransferState()

    var body: some View {
        List {
            DataSection(state: transfer, transfer: DataTransfer(model: model))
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
                Text("Archived")
            } footer: {
                if !archived.isEmpty { Text("Archived projects keep their entries. Swipe left to delete one permanently.") }
            }
            AdvancedSection(model: model)
            Section("About") {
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
        .dataTransferPresentation(transfer, transfer: DataTransfer(model: model))
        .onChange(of: transfer.sheet == nil) { reload() }   // an import may have added archived projects
        .onAppear(perform: reload)
    }

    private func reload() { archived = model.archivedProjects() }

    private func restore(_ project: Project) {
        if model.setArchived(project, false) { reload() }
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
                .buttonStyle(.textTarget)   // only the button, not the whole row, restores
                .accessibilityIdentifier("restore-\(project.name)")
        }
    }
}
