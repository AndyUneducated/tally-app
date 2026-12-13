import EventLogCore
import SwiftData
import SwiftUI
import UIKit

struct HomeView: View {
    let model: HomeModel

    /// Set once the user has swiped a tile open, which hides the first-run hint. (A new key: the
    /// gestures changed in 0.6.12, so someone who knew the old ones sees the hint once more.)
    @AppStorage("didLearnTileGestures") private var didLearnTileGestures = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailProject: Project?
    @State private var showSettings = false
    /// The tile swiped open to show its "Edit" button, if any. One at a time.
    @State private var swipedOpen: UUID?
    /// The tile a dragged tile is over, outlined in its color.
    @State private var dropTarget: UUID?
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
                        NewProjectTile()
                            .onTapGesture { closeSwiped(); editorTarget = .new }
                            .accessibilityIdentifier("tile-new")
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
                ProjectEditorView(project: project, model: model) { showDetails(of: project) }
            }
        }
        // The tray's expanded field list shows the time row only under Precise time.
        .environment(\.advancedFeatures, model.advanced.features)
        // While the tray is up its own copy of the alert shows (an alert cannot cover a sheet).
        .saveFailedAlert(model, isActive: detailProject == nil && !showSettings && model.tray == nil)
        .onAppear { model.reload() }
        // The tray belongs to the logging grid; it closes for the pages pushed from it, for the
        // project editor. A tile swiped open closes when anything else opens.
        .onChange(of: detailProject?.id) { _, id in if id != nil { model.dismissTray(); swipedOpen = nil } }
        .onChange(of: showSettings) { _, shown in if shown { model.dismissTray(); swipedOpen = nil } }
        .onChange(of: editorTarget?.id) { _, id in if id != nil { model.dismissTray(); swipedOpen = nil } }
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

    /// The project editor's "History & statistics": the editor closes, then the detail page opens.
    private func showDetails(of project: Project) {
        editorTarget = nil
        Task { @MainActor in
            // A page cannot be pushed under a sheet that is still leaving.
            try? await Task.sleep(for: .milliseconds(400))
            detailProject = project
        }
    }

    private func closeSwiped() {
        if swipedOpen != nil { withAnimation(.snappy(duration: 0.25)) { swipedOpen = nil } }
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

    /// Date and title on the left, the gear on the right; at accessibility sizes the gear drops
    /// below the title instead of squeezing it.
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
        } else if !didLearnTileGestures {
            Text("Tap to log. Swipe left to edit. Touch and hold to reorder.")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        }
    }

    private func tile(for project: Project) -> some View {
        let color = Theme.projectColor(project.colorIndex)
        return SwipeRevealTile(
            isOpen: swipedOpen == project.id,
            tint: color,
            onOpenChange: { open in
                swipedOpen = open ? project.id : nil
                if open { didLearnTileGestures = true }
            },
            onEdit: { editorTarget = .edit(project) },
            editIdentifier: "tile-edit-\(project.name)"
        ) {
            ProjectTile(project: project, summary: model.summary(for: project))
                .overlay {
                    if dropTarget == project.id {
                        RoundedRectangle(cornerRadius: Theme.Radius.tile).stroke(color, lineWidth: 2)
                    }
                }
                .accessibilityIdentifier("tile-\(project.name)")
                .onTapGesture {
                    // A tile swiped open closes on the next tap instead of logging.
                    guard swipedOpen == nil else { return closeSwiped() }
                    // A box in the tray may be typing: the keyboard goes before the tray changes,
                    // or the sheet and the keyboard re-lay each other out without end.
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    model.tap(project)
                }
                // Touch and hold lifts the tile; dropping it on another moves it to that place.
                .draggable(project.id.uuidString)
                .accessibilityAction(named: Text("Edit")) { editorTarget = .edit(project) }
                .accessibilityAction(named: Text("Move earlier")) { move(project, by: -1) }
                .accessibilityAction(named: Text("Move later")) { move(project, by: 1) }
        }
        .dropDestination(for: String.self) { items, _ in
            dropTarget = nil
            guard let id = items.first,
                  let moved = model.projects.first(where: { $0.id.uuidString == id })
            else { return false }
            withAnimation(.snappy(duration: 0.3)) { model.move(moved, onto: project) }
            return true
        } isTargeted: { targeted in
            if targeted { dropTarget = project.id } else if dropTarget == project.id { dropTarget = nil }
        }
    }

    /// VoiceOver's reordering: one place earlier or later.
    private func move(_ project: Project, by step: Int) {
        guard let index = model.projects.firstIndex(where: { $0.id == project.id }),
              model.projects.indices.contains(index + step) else { return }
        model.move(project, onto: model.projects[index + step])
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

/// What the project editor sheet is for. A tile's swipe-left "Edit" opens it; the project detail
/// screen offers the same editor.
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
