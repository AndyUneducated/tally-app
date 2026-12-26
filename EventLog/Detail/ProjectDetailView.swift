import EventLogCore
import Observation
import SwiftData
import SwiftUI

/// A project's "since last" number and its history. Reached from a
/// tile's swipe ("History") or the project editor.
struct ProjectDetailView: View {
    let project: Project
    let model: HomeModel

    @Environment(\.dismiss) private var dismiss
    @State private var sheet: DetailSheet?
    /// What to open once the current sheet has finished closing (two sheets cannot overlap).
    @State private var followUp: FollowUp?
    @State private var entryToDelete: Entry?
    @State private var projectToDelete: Project?
    @State private var confirmingArchive = false
    @State private var exportFailed = false
    @State private var isExporting = false
    /// The sheet that is up, so its export file can be removed once it closes.
    @State private var lastSheet: DetailSheet?
    @State private var page = ProjectDetailPage()
    @State private var statistics = StatisticsLoader()
    @State private var showsStatistics = false
    @State private var showsSiri = false
    /// Bumped after anything that changes entries, so the list and the card are read afresh.
    @State private var refresh = 0

    private enum DetailSheet: Identifiable {
        case editor, pickDate
        case required(LocalDay)
        case entry(Entry)
        case share(DataTransfer.ExportFile)

        var id: String {
            switch self {
            case .editor: "editor"
            case .pickDate: "pickDate"
            case .required(let day): "required-\(day.key)"
            case .entry(let entry): "entry-\(entry.id)"
            case .share(let file): "share-\(file.url.path)"
            }
        }
    }

    private enum FollowUp {
        case startPast(LocalDay)
        case openEntry(Entry)
    }

    var body: some View {
        if page.isGone {
            Theme.background.ignoresSafeArea()
        } else {
            content
        }
    }

    private var content: some View {
        let _ = refresh
        return List {
            Section {
                SinceLastCard(summary: model.summary(for: project))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if features.showsPrediction(predictsNext: project.predictsNext) {
                Section {
                    PredictionCard(prediction: statistics.prediction, today: model.today)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                DetailStatisticsCard(statistics: statistics.statistics, color: Theme.projectColor(project.colorIndex)) {
                    showsStatistics = true
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section {
                let entries = sortedEntries
                if entries.isEmpty {
                    Text("No entries yet")
                        .foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.tile)
                }
                ForEach(entries) { entry in
                    Button { sheet = .entry(entry) } label: {
                        EntryHistoryRow(entry: entry, showsTime: features.showsTime(tracksTime: project.tracksTime), today: model.today)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.tile)
                    .swipeActions {
                        Button("Delete", role: .destructive) { entryToDelete = entry }
                    }
                    .accessibilityIdentifier("history-row")
                }
            } header: {
                Text("History")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(Text(verbatim: project.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menu } }
        .onChange(of: sheet?.id) { if let sheet { lastSheet = sheet } }
        .sheet(item: $sheet, onDismiss: sheetDismissed) { sheet in
            switch sheet {
            case .editor:
                ProjectEditorView(project: project, model: model)
            case .pickDate:
                PastEntryDateSheet { followUp = .startPast($0) }
            case .required(let day):
                RequiredFieldsSheet(project: project, day: day) { followUp = .openEntry($0) }
                    .environment(\.advancedFeatures, features)
            case .entry(let entry):
                EntrySheet(entry: entry).environment(\.advancedFeatures, features)
            case .share(let file):
                ShareSheet(url: file.url)
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showsSiri) { AddToSiriSheet(project: project) }
        .alert("Delete this entry?", isPresented: Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let entry = entryToDelete { model.delete(entry); refresh += 1 }
                entryToDelete = nil
            }
            Button("Cancel", role: .cancel) { entryToDelete = nil }
        } message: {
            Text("This can't be undone.")
        }
        .alert("Archive “\(project.name)”?", isPresented: $confirmingArchive) {
            Button("Archive") { archive() }
                .keyboardShortcut(.defaultAction)   // the preferred (bold) action
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will leave the home screen. You can restore it in Settings.")
        }
        .busyOverlay(isExporting)
        .alert("Couldn't export", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The export file couldn't be created. Try again.")
        }
        .navigationDestination(isPresented: $showsStatistics) { StatisticsView(project: project, model: model) }
        // Once per appearance, after each change here (an entry edited, deleted or added), when
        // Siri or the widget adds an entry meanwhile, and
        // when the day changes (the model's `today` moves at midnight).
        .task(id: "\(refresh)-\(model.today.key)-\(project.entries?.count ?? 0)") {
            await statistics.load(project, today: model.today, showsTime: features.showsTime(tracksTime: project.tracksTime))
        }
        .projectDeleteAlert($projectToDelete) { delete($0) }
        .saveFailedAlert(model)
    }

    private var menu: some View {
        Menu {
            Button { sheet = .editor } label: { Label("Edit project", systemImage: "pencil") }
                .accessibilityIdentifier("detail-edit")
            Button { sheet = .pickDate } label: { Label("Log a past entry", systemImage: "calendar.badge.plus") }
                .accessibilityIdentifier("detail-add-past")
            Button(action: exportProject) { Label("Export this project", systemImage: "square.and.arrow.up") }
                .accessibilityIdentifier("detail-export")
            Button { showsSiri = true } label: { Label("Add to Siri", systemImage: "mic") }
                .accessibilityIdentifier("detail-add-siri")
            Divider()
            Button { confirmingArchive = true } label: { Label("Archive", systemImage: "archivebox") }
                .accessibilityIdentifier("detail-archive")
            Button(role: .destructive) { projectToDelete = project } label: { Label("Delete project", systemImage: "trash") }
                .accessibilityIdentifier("detail-delete")
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("detail-menu")
    }

    /// Newest day first; within a day, latest time first (an entry without one by when it was made).
    private var sortedEntries: [Entry] {
        (project.entries ?? []).sorted {
            ($0.dayKey, $0.occurredAt ?? $0.createdAt, $0.createdAt) > ($1.dayKey, $1.occurredAt ?? $1.createdAt, $1.createdAt)
        }
    }

    private var features: AdvancedFeatures { model.advanced.features }

    // MARK: - Actions

    private func sheetDismissed() {
        if case .share(let file) = lastSheet { DataTransfer.discard(file) }
        lastSheet = nil
        refresh += 1
        model.entryChanged()   // an entry sheet may have changed values or the day
        guard let next = followUp else { return }
        followUp = nil
        switch next {
        case .openEntry(let entry):
            sheet = .entry(entry)
        case .startPast(let day):
            if model.hasRequiredFields(project) {
                sheet = .required(day)
            } else if let entry = model.logPast(project, on: day) {
                sheet = .entry(entry)
            }
        }
    }

    private func exportProject() {
        guard !isExporting else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            do { sheet = .share(try await DataTransfer(model: model).export(project)) } catch { exportFailed = true }
        }
    }

    private func archive() {
        if page.archive(project, in: model) { dismiss() }
    }

    private func delete(_ target: Project) {
        if page.delete(target, in: model) { dismiss() }
    }
}

/// What the detail page remembers about archiving and deleting, apart from the view so it can be
/// tested. A failed write leaves the page as it was; the model's `saveFailed` raises the alert.
@MainActor @Observable
final class ProjectDetailPage {
    /// True once the project is deleted, so nothing reads the dead model while the page pops.
    private(set) var isGone = false

    func archive(_ project: Project, in model: HomeModel) -> Bool {
        model.setArchived(project, true)
    }

    func delete(_ project: Project, in model: HomeModel) -> Bool {
        guard model.delete(project) else { return false }
        isGone = true
        return true
    }
}

/// The one number at the top: when the project was last logged.
private struct SinceLastCard: View {
    let summary: ProjectSummary

    var body: some View {
        let relative = RelativeDay(summary: summary)
        VStack(alignment: .leading, spacing: 2) {
            Text("Last logged")
                .font(.caption)
                .foregroundStyle(Theme.textMuted)
            StatusLine(relative: relative, bigSize: 30, smallSize: 13)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Last logged"))
        .accessibilityValue(StatusText(relative).plainText)
        .accessibilityIdentifier("detail-since-last")
    }
}
