import EventLogCore
import SwiftUI

/// Settings' "Backups": what the app copied by itself, a copy on demand, and going back to one.
struct BackupsView: View {
    let model: HomeModel
    let store: BackupStore

    @State private var backups: [Backup] = []
    @State private var chosen: Backup?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                Button("Back up now") {
                    do { try store.make(.manual) } catch { failed = true }
                    reload()
                }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("backup-now")
            } footer: {
                Text("Tally makes a backup once a day when something changed, and before an update, an import, a restore or deleting a project. Backups stay on this device and go when Tally is deleted: export your data to keep a copy elsewhere.")
            }
            Section {
                if backups.isEmpty {
                    Text("No backups yet")
                        .foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.tile)
                }
                ForEach(backups) { backup in
                    Button { chosen = backup } label: { row(backup) }
                        .listRowBackground(Theme.tile)
                        .accessibilityIdentifier("backup-\(backup.reason.rawValue)")
                }
            } footer: {
                if !backups.isEmpty { Text("Tap a backup to restore it.") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Backups")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .alert("Restore this backup?", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
               presenting: chosen) { backup in
            Button("Restore", role: .destructive) { model.restoreBackup(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Everything in Tally is replaced with this backup (projects: \(backup.projects), entries: \(backup.entries)). Your current data is backed up first.")
        }
        .alert("Couldn't back up", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the device has free space, then try again.")
        }
    }

    private func row(_ backup: Backup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(backup.date, format: .dateTime.year().month().day().hour().minute())
                .foregroundStyle(Theme.textPrimary)
            Text("\(Text(Self.title(of: backup.reason))) · Projects: \(backup.projects), entries: \(backup.entries)")
                .scaledFont(13, relativeTo: .footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func reload() { backups = store.list() }

    static func title(of reason: Backup.Reason) -> LocalizedStringResource {
        switch reason {
        case .daily: "Automatic"
        case .manual: "Made by you"
        case .update: "Before an update"
        case .delete: "Before deleting a project"
        case .import: "Before an import"
        case .restore: "Before a restore"
        }
    }
}
