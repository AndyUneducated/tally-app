import EventLogCore
import SwiftUI

/// Before a Since export is merged: what it would add and what is already here. Import / Cancel.
struct SinceImportSheet: View {
    let document: ExportDocument
    let summary: SinceImportSummary
    let transfer: DataTransfer
    let onDone: (TransferState.Message?) -> Void

    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("New projects", summary.newProjects)
                    row("New entries", summary.newEntries)
                    if summary.newFields > 0 { row("New fields", summary.newFields) }
                    if summary.newOptions > 0 { row("New options", summary.newOptions) }
                    row("Entries already here", summary.existingEntries)
                } footer: {
                    if summary.hasChanges {
                        Text("Entries already here are skipped, never overwritten.")
                    } else {
                        Text("Everything in this file is already here. Nothing to import.")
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
        .presentationDetents([.medium, .large])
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
        do {
            let result = try transfer.importArchive(document)
            onDone(TransferState.Message(
                title: "Import complete",
                text: String(localized: "New projects: \(result.newProjects). New entries: \(result.newEntries).")))
        } catch {
            failure = String(localized: DataTransfer.message(for: error))
        }
    }
}
