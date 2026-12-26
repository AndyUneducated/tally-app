import EventLogCore
import SwiftUI

/// The store did not open. Nothing here deletes anything: replacing the store moves its files aside.
struct StoreErrorView: View {
    let session: AppSession
    let failure: AppSession.Failure

    @State private var latest: Backup?
    @State private var confirmingRestore = false
    @State private var confirmingNew = false
    @State private var shared: DataTransfer.ExportFile?
    @State private var shareFailed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Text("Can't open your data")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("store-error")
                    Text(failure == .noAccess
                         ? "Tally can't reach the place its data is kept. Restart your device, then open Tally again."
                         : "Try again first. If it keeps happening, restore a backup or send the data files to someone who can look at them.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                VStack(spacing: 12) {
                    Button("Try again") { session.open(); reload() }
                        .buttonStyle(.primary)
                        .accessibilityIdentifier("store-retry")
                    if failure == .unreadable { rescue }
                }
            }
            .padding(32)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .background(Theme.background)
        .onAppear(perform: reload)
        .sheet(item: $shared, onDismiss: nil) { file in
            ShareSheet(url: file.url).presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .alert("Couldn't export", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The export file couldn't be created. Try again.")
        }
    }

    @ViewBuilder private var rescue: some View {
        if let latest {
            Button("Restore the latest backup") { confirmingRestore = true }
                .buttonStyle(.textTarget)
                .accessibilityIdentifier("store-restore")
                .alert("Restore this backup?", isPresented: $confirmingRestore) {
                    Button("Restore") { session.replaceUnreadableStore(with: latest) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(latest.date.formatted(date: .abbreviated, time: .shortened)) (projects: \(latest.projects), entries: \(latest.entries)). The files that can't be opened are kept.")
                }
        }
        Button("Share the data files") {
            do { shared = try DataTransfer.rawStore(session.backups) } catch { shareFailed = true }
        }
        .buttonStyle(.textTarget)
        .accessibilityIdentifier("store-share")
        Button("Start with empty data") { confirmingNew = true }
            .buttonStyle(.neutralTextTarget)
            .accessibilityIdentifier("store-new")
            .alert("Start with empty data?", isPresented: $confirmingNew) {
                Button("Start empty", role: .destructive) { session.replaceUnreadableStore(with: nil) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Tally starts without projects. Share the data files first: they stay on this device, but only until Tally is deleted.")
            }
    }

    private func reload() { latest = session.backups?.list().first { $0.projects > 0 } }
}
