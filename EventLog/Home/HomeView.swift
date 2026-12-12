import EventLogCore
import SwiftData
import SwiftUI
import UIKit

struct HomeView: View {
    let model: HomeModel

    @AppStorage("didLongPress") private var didLongPress = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailProject: Project?
    @State private var showSettings = false
    @State private var isEditing = false
    @State private var editorTarget: EditorTarget?
    /// A widget link's project, waiting for the pages and sheets that covered the grid to close.
    @State private var deferredRequired: Project?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// On iPhone (and a narrow iPad window) two columns; one at accessibility sizes, where a
    /// half-width tile cannot hold large text. On a full-width iPad as many as fit, so the tiles
    /// keep about the size they have on a phone instead of stretching across the screen.
    private var columns: [GridItem] {
        if sizeClass == .regular {
            let minimum: CGFloat = typeSize.isAccessibilitySize ? 360 : 200
            return [GridItem(.adaptive(minimum: minimum), spacing: 10)]
        }
        let count = typeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(model.projects) { project in
                            tile(for: project)
                        }
                        if !isEditing {
                            NewProjectTile()
                                .onTapGesture { editorTarget = .new }
                                .accessibilityIdentifier("tile-new")
                        }
                    }
                    footnote
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            // Room under the last tiles for the tray, so they can scroll clear of it.
            .contentMargins(.bottom, model.tray != nil ? model.trayHeight : 0, for: .scrollContent)
            // Eased as the tray comes and goes, so the grid does not jump when it closes.
            .animation(.easeOut(duration: 0.3), value: model.tray != nil)
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailProject) { ProjectDetailView(project: $0, model: model) }
            .navigationDestination(isPresented: $showSettings) { SettingsView(model: model) }
        }
        // One sheet at a time: the tray, the required-fields sheet or the project editor. Switching
        // from one to another (a tile with required fields tapped under the tray, "Log" in the
        // required-fields sheet) is one item change, which the system turns into dismiss-then-present.
        .sheet(item: sheet) { sheet in
            switch sheet {
            case .tray:
                DetailTray(model: model)
            case .required(let project):
                RequiredFieldsSheet(project: project) { model.completeRequired($0) }
            case .editor(.new):
                ProjectEditorView(project: nil, model: model)
            case .editor(.edit(let project)):
                ProjectEditorView(project: project, model: model)
            }
        }
        // The tray's expanded field list shows the time row only under Precise time.
        .environment(\.advancedFeatures, model.advanced.features)
        // While the tray is up its own copy of the alert shows (an alert cannot cover a sheet).
        .saveFailedAlert(model, isActive: detailProject == nil && !showSettings && model.tray == nil)
        .onAppear { model.reload() }
        // The tray belongs to the logging grid; it closes for the pages pushed from it, for the
        // project editor and while the grid is being reordered.
        .onChange(of: detailProject?.id) { _, id in if id != nil { model.dismissTray() } }
        .onChange(of: showSettings) { _, shown in if shown { model.dismissTray() } }
        .onChange(of: editorTarget?.id) { _, id in if id != nil { model.dismissTray() } }
        .onChange(of: isEditing) { _, editing in if editing { model.dismissTray() } }
        .onChange(of: scenePhase) { _, phase in
            // Siri, the widget or a new day may have changed what the tiles show.
            if phase == .active {
                model.reload()
                model.reminders.sync()
            }
            if phase == .background { model.trayFlushToWidgets() }
        }
        // The widget opens the app for a project with required fields.
        .onOpenURL(perform: openLogLink)
        // A new day (midnight, a time zone or clock change) while the app stays in the foreground.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            model.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.reload()
        }
    }

    /// The widget's link for a project with required fields. Validated before anything closes;
    /// then whatever covers the grid (detail or Settings page, entry sheet, project editor) is
    /// closed, and only after that is the required-fields sheet asked for.
    private func openLogLink(_ url: URL) {
        guard let project = model.requiredFieldsTarget(for: url) else { return }
        let covered = detailProject != nil || showSettings || editorTarget != nil
            || (model.pendingRequired != nil && model.pendingRequired?.id != project.id)
        guard covered else {
            model.askForRequiredFields(project)
            return
        }
        deferredRequired = project
        detailProject = nil
        showSettings = false
        editorTarget = nil
        model.pendingRequired = nil
        Task { @MainActor in
            // Let the closing pages and sheets finish; a sheet cannot appear while another leaves.
            try? await Task.sleep(for: .milliseconds(600))
            guard let waiting = deferredRequired else { return }
            deferredRequired = nil
            model.askForRequiredFields(waiting)
        }
    }

    /// The one sheet the home screen shows, if any. The project editor wins over the
    /// required-fields sheet, which wins over the tray. Closing it clears the state behind it.
    private var sheet: Binding<HomeSheet?> {
        Binding(
            get: {
                if let editorTarget { return .editor(editorTarget) }
                if let project = model.pendingRequired { return .required(project) }
                return model.tray != nil ? .tray : nil
            },
            set: { new in
                guard new == nil else { return }
                if editorTarget != nil {
                    editorTarget = nil
                } else if model.pendingRequired != nil {
                    model.pendingRequired = nil
                } else {
                    model.dismissTray()
                }
            })
    }

    /// Noon of `model.today`, so the header follows the model's day (and its rollover).
    private var headerDate: Date {
        let day = model.today
        return Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
    }

    @ScaledMetric(relativeTo: .body) private var scaledGearSize: CGFloat = 32
    /// The gear grows with text but stays a sensible button.
    private var gearSize: CGFloat { min(scaledGearSize, 52) }

    /// Date and title on the left, "Reorder" and the gear on the right; at accessibility sizes the
    /// controls drop below the title instead of squeezing it.
    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .bottom))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerDate, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .scaledFont(13, relativeTo: .footnote)
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                Text("Today")
                    .scaledFont(30, weight: .bold, relativeTo: .largeTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 12) {
                if !model.projects.isEmpty {
                    Button(isEditing ? "Done" : "Reorder") { withAnimation { isEditing.toggle() } }
                        .scaledFont(15, weight: isEditing ? .semibold : .regular, relativeTo: .subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .buttonStyle(.neutralTextTarget)
                        .accessibilityIdentifier("edit-toggle")
                }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .scaledFont(14, relativeTo: .subheadline)
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: gearSize, height: gearSize)
                        .background(Theme.tile, in: .circle)
                        .overlay(Circle().stroke(Theme.tileBorder, lineWidth: 1))
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("settings")
            }
        }
        .padding(.top, 12)
        // At accessibility sizes the controls sit on their own line under the title; keep the
        // (larger) gear well clear of the first tile.
        .padding(.bottom, typeSize.isAccessibilitySize ? 24 : 16)
    }

    @ViewBuilder private var footnote: some View {
        if model.projects.isEmpty {
            Text("Tap + to create your first project")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        } else if !didLongPress {
            Text("Tap to log. Touch and hold for details.")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        }
    }

    @ViewBuilder private func tile(for project: Project) -> some View {
        let base = ProjectTile(project: project, summary: model.summary(for: project))
            .accessibilityIdentifier("tile-\(project.name)")
        if isEditing {
            base
                .onTapGesture { editorTarget = .edit(project) }
                .draggable(project.id.uuidString)
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first,
                          let moved = model.projects.first(where: { $0.id.uuidString == id })
                    else { return false }
                    model.move(moved, onto: project)
                    return true
                }
        } else {
            base
                .onTapGesture {
                    // A box in the tray may be typing: the keyboard goes before the tray changes,
                    // or the sheet and the keyboard re-lay each other out without end.
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    model.tap(project)
                }
                .onLongPressGesture {
                    didLongPress = true
                    detailProject = project
                }
                .accessibilityAction(named: Text("Details")) { detailProject = project }
        }
    }
}

/// The home screen's sheets. The tray keeps one identity across logs, so a new log replaces its
/// content in place instead of closing and reopening it.
private enum HomeSheet: Identifiable {
    case tray
    case required(Project)
    case editor(EditorTarget)

    var id: String {
        switch self {
        case .tray: "tray"
        case .required(let project): "required-\(project.id.uuidString)"
        case .editor(let target): "editor-\(target.id)"
        }
    }
}

/// What the project editor sheet is for. Tapping a tile while the grid is being edited opens it;
/// the project detail screen offers the same editor.
private enum EditorTarget: Identifiable {
    case new
    case edit(Project)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let project): project.id.uuidString
        }
    }
}
