import EventLogCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// What the export and import flow is showing: one sheet at a time, then perhaps an alert.
@MainActor @Observable
final class TransferState {
    enum Sheet: Identifiable {
        case share(DataTransfer.ExportFile)
        case since(ExportDocument, SinceImportSummary)
        case csv(CSVTable, suggestedName: String)

        var id: String {
            switch self {
            case .share(let file): "share-\(file.url.path)"
            case .since(let document, _): "since-\(document.exportedAt)"
            case .csv(let table, let name): "csv-\(name)-\(table.rows.count)"
            }
        }
    }

    struct Message: Identifiable {
        let id = UUID()
        let title: LocalizedStringResource
        let text: String
    }

    var sheet: Sheet? {
        didSet {
            // The exported file is only needed while its share sheet is up.
            if case .share(let file) = oldValue, sheet?.id != oldValue?.id { DataTransfer.discard(file) }
        }
    }
    var choosingFile = false
    /// Exporting, or reading a picked file.
    private(set) var isBusy = false
    var message: Message?
    /// Shown once the sheet has finished closing (an alert cannot rise over a closing sheet).
    var messageAfterSheet: Message?

    /// Exports (everything, or one project) and opens the share sheet; an alert if it fails.
    func export(_ project: Project?, with transfer: DataTransfer) {
        Task {
            await busy {
                do {
                    sheet = .share(try await transfer.export(project))
                } catch {
                    message = Message(title: "Couldn't export",
                                      text: String(localized: "The export file couldn't be created. Try again."))
                }
            }
        }
    }

    func busy(_ work: () async -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        await work()
        isBusy = false
    }
}

/// Settings' "Data" section: export everything, import a file.
struct DataSection: View {
    let state: TransferState
    let transfer: DataTransfer

    var body: some View {
        Section {
            Button { state.export(nil, with: transfer) } label: {
                Label("Export all data", systemImage: "square.and.arrow.up")
            }
            .listRowBackground(Theme.tile)
            .accessibilityIdentifier("settings-export")
            Button { state.choosingFile = true } label: {
                Label("Import…", systemImage: "square.and.arrow.down")
            }
            .listRowBackground(Theme.tile)
            .accessibilityIdentifier("settings-import")
            if let backups = transfer.model.backups {
                NavigationLink { BackupsView(model: transfer.model, store: backups) } label: {
                    Label("Backups", systemImage: "clock.arrow.circlepath")
                }
                .listRowBackground(Theme.tile)
                .accessibilityIdentifier("settings-backups")
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Exports a .zip file: each project as a CSV table, all data as JSON, and a README that explains them. Import takes such a file back, or any CSV table.")
        }
        .foregroundStyle(Theme.textPrimary)
    }
}

extension View {
    /// Dims and blocks the screen, with a spinner, while an import or export runs.
    func busyOverlay(_ isBusy: Bool) -> some View {
        overlay {
            if isBusy {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    ProgressView().controlSize(.large)
                        .padding(24)
                        .background(.regularMaterial, in: .rect(cornerRadius: Theme.Radius.tile))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Working…")
                .accessibilityAddTraits(.isModal)
            }
        }
        .interactiveDismissDisabled(isBusy)
    }

    /// The sheets, file picker and alerts of the export and import flow.
    func dataTransferPresentation(_ state: TransferState, transfer: DataTransfer) -> some View {
        modifier(DataTransferPresentation(state: state, transfer: transfer))
    }
}

private struct DataTransferPresentation: ViewModifier {
    @Bindable var state: TransferState
    let transfer: DataTransfer

    func body(content: Content) -> some View {
        content
            .busyOverlay(state.isBusy)
            .sheet(item: $state.sheet, onDismiss: showPendingMessage) { sheet in
                switch sheet {
                case .share(let file):
                    ShareSheet(url: file.url)
                        .presentationDetents([.medium, .large])
                        .ignoresSafeArea()
                case .since(let document, let summary):
                    SinceImportSheet(document: document, summary: summary, transfer: transfer, onDone: finish)
                case .csv(let table, let name):
                    CSVImportSheet(table: table, suggestedName: name, transfer: transfer, onDone: finish)
                }
            }
            .fileImporter(isPresented: $state.choosingFile,
                          allowedContentTypes: [.zip, .json, .commaSeparatedText, .plainText]) { result in
                guard case .success(let url) = result else { return }
                open(url)
            }
            #if DEBUG
            .task { openDebugSample() }
            #endif
            .alert(Text(state.message?.title ?? "Import complete"),
                   isPresented: Binding(get: { state.message != nil }, set: { if !$0 { state.message = nil } }),
                   presenting: state.message) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(verbatim: message.text)
            }
    }

    private func open(_ url: URL) {
        Task { @MainActor in await state.busy { await read(url) } }
    }

    private func read(_ url: URL) async {
        let next: TransferState.Sheet
        do {
            switch try await DataTransfer.read(url) {
            case .since(let document):
                next = .since(document, try await transfer.summarize(document))
            case .csv(let table):
                next = .csv(table, suggestedName: url.deletingPathExtension().lastPathComponent)
            }
        } catch {
            state.message = .init(title: "Couldn't import", text: String(localized: DataTransfer.message(for: error)))
            return
        }
        // The file picker may still be closing; a sheet asked for then may not appear.
        try? await Task.sleep(for: .milliseconds(400))
        state.sheet = next
    }

    #if DEBUG
    /// `-debugImportSample since|csv` (DEBUG only): opens a bundled sample as if it had been
    /// picked, once per launch, so screenshots can reach the import sheets past the file picker.
    private func openDebugSample() {
        guard !DebugImportSample.opened,
              let url = DebugImportSample.url(for: UserDefaults.standard.string(forKey: "debugImportSample")) else { return }
        DebugImportSample.opened = true
        open(url)
    }
    #endif

    /// An import sheet finished: close it, then show `message` (nil: cancelled).
    private func finish(_ message: TransferState.Message?) {
        state.messageAfterSheet = message
        state.sheet = nil
    }

    private func showPendingMessage() {
        guard let pending = state.messageAfterSheet else { return }
        state.messageAfterSheet = nil
        state.message = pending
    }
}
