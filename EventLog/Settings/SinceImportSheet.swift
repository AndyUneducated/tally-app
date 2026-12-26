import EventLogCore
import SwiftUI

/// Before a Since export is merged: what it would add and what is already here. Import / Cancel.
struct SinceImportSheet: View {
    let document: ExportDocument
    let summary: SinceImportSummary
    let transfer: DataTransfer
    let onDone: (TransferState.Message?) -> Void

    @State private var failure: String?
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("New projects", summary.newProjects)
                    row("New entries", summary.newEntries)
                    if summary.newFields > 0 { row("New details", summary.newFields) }
                    if summary.newOptions > 0 { row("New options", summary.newOptions) }
                    row("New values", summary.newValues)
                    row("Entries already here", summary.existingEntries)
                    if skipped > 0 { row("Skipped as invalid", skipped) }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if summary.hasChanges {
                            Text("Entries already here are skipped, never overwritten.")
                        } else {
                            Text("Everything in this file is already here. Nothing to import.")
                        }
                        if skipped > 0 {
                            Text("Some items in the file can't be read by this version or clash with others; they are left out.")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Import data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: runImport)
                        .disabled(!summary.hasChanges)
                        .accessibilityIdentifier("import-confirm")
                }
            }
            .alert("Couldn't import", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
        }
        .busyOverlay(isImporting)
        .presentationDetents([.medium, .large])
    }

    private var skipped: Int {
        summary.skippedValues + summary.skippedFields + summary.skippedEntries + summary.skippedOptions
    }

    private func row(_ title: LocalizedStringResource, _ value: Int) -> some View {
        LabeledContent {
            Text(value, format: .number)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
        } label: {
            Text(title).foregroundStyle(Theme.textPrimary)
        }
        .listRowBackground(Theme.tile)
    }

    private func runImport() {
        guard !isImporting else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let result = try await transfer.importArchive(document)
                onDone(TransferState.Message(
                    title: "Import complete",
                    text: String(localized: "New projects: \(result.newProjects). New entries: \(result.newEntries).")))
            } catch {
                failure = String(localized: DataTransfer.message(for: error))
            }
        }
    }
}
