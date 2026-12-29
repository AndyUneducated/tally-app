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
    /// The tile swiped open to show one of its buttons, if any, and which. One at a time.
    @State private var swipedOpen: UUID?
    @State private var swipedSide: TileSwipeSide = .details
    /// A tile's "Log past": the date, then the required details if any, then the new entry.
    @State private var past: PastStep?
    /// The step after the one whose sheet is closing.
    @State private var pastNext: PastStep?
    /// Touch and hold reordering.
    @State private var reorder = TileReorder()
    @State private var scrollPosition = ScrollPosition()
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
                        ForEach(shownProjects) { project in
                            tile(for: project)
                        }
                        NewProjectTile()
                            .onTapGesture { closeSwiped(); editorTarget = .new }
                            .accessibilityIdentifier("tile-new")
                    }
                    .coordinateSpace(.named("grid"))
                    .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { reorder.gridOrigin = $0 }
                    footnote
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [geometry.contentOffset.y + geometry.contentInsets.top,
                 geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                    - geometry.containerSize.height]
            } action: { _, scroll in
                reorder.scrollY = scroll[0]
                reorder.maxScrollY = scroll[1]
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.viewport = $0 }
            .overlay { heldTile }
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
        .sheet(item: sheet, onDismiss: sheetDismissed) { sheet in
            switch sheet {
            case .past(.pickDate(let project, _)):
                PastEntryDateSheet { day in
                    if model.hasRequiredFields(project) {
                        pastNext = .required(project, day)
                    } else if let entry = model.logPast(project, on: day) {
                        pastNext = .entry(entry)
                    }
                }
            case .past(.required(let project, let day)):
                RequiredFieldsSheet(project: project, day: day) { pastNext = .entry($0) }
            case .past(.entry(let entry)):
                EntrySheet(entry: entry)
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
        .onAppear {
            model.reload()
            reorder.scrollTo = { scrollPosition.scrollTo(y: $0) }
            reorder.commit = { model.reorder(to: $0) }
        }
        // The tray belongs to the logging grid; it closes for the pages pushed from it, for the
        // project editor. A tile swiped open closes when anything else opens.
        .onChange(of: detailProject?.id) { _, id in if id != nil { model.dismissTray(); swipedOpen = nil } }
        .onChange(of: showSettings) { _, shown in if shown { model.dismissTray(); swipedOpen = nil } }
        .onChange(of: editorTarget?.id) { _, id in if id != nil { model.dismissTray(); swipedOpen = nil } }
        .onChange(of: past?.id) { _, id in if id != nil { model.dismissTray(); swipedOpen = nil } }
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

    /// The grid's projects: in the order being tried while a tile is held.
    private var shownProjects: [Project] {
        guard reorder.isActive else { return model.projects }
        let byID = Dictionary(model.projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return reorder.order.compactMap { byID[$0] }
    }

    /// The copy of the held tile that follows the finger, over the grid.
    private var heldTile: some View {
        GeometryReader { proxy in
            if let id = reorder.dragging, let project = model.projects.first(where: { $0.id == id }) {
                let origin = proxy.frame(in: .global).origin
                ProjectTile(project: project, summary: model.summary(for: project))
                    .frame(width: reorder.floating.width, height: reorder.floating.height)
                    .scaleEffect(reorder.lifted ? 1.06 : 1)
                    .shadow(color: .black.opacity(reorder.lifted ? 0.22 : 0), radius: 14, y: 8)
                    .position(x: reorder.floating.midX - origin.x, y: reorder.floating.midY - origin.y)
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }

    /// A sheet has closed: the next step of "Log past" opens, or the grid shows what was logged.
    private func sheetDismissed() {
        if let next = pastNext {
            pastNext = nil
            past = next
        } else {
            model.entryChanged()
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
        let covered = detailProject != nil || showSettings || editorTarget != nil || past != nil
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
                if let past { return .past(past) }
                if let project = model.pendingRequired { return .required(project) }
                return model.tray != nil ? .tray : nil
            },
            set: { new in
                guard new == nil else { return }
                if editorTarget != nil {
                    editorTarget = nil
                } else if past != nil {
                    past = nil
                } else if model.pendingRequired != nil {
                    model.pendingRequired = nil
                } else {
                    model.dismissTray()
                }
            })
    }

    /// Noon of `model.today`, so the header follows the model's day (and its rollover).
    private var headerDate: Date {
        model.today.date() ?? .now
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
            Text("Tap to log. Swipe left for details, right to log a past day. Touch and hold to reorder.")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        }
    }

    private func tile(for project: Project) -> some View {
        let color = Theme.projectColor(project.colorIndex)
        return SwipeRevealTile(
            open: swipedOpen == project.id ? swipedSide : nil,
            tint: color,
            onOpenChange: { side in
                if let side { swipedSide = side }
                swipedOpen = side != nil ? project.id : nil
                if side != nil { didLearnTileGestures = true }
            },
            onDetails: {
                didLearnTileGestures = true
                detailProject = project
            },
            onLogPast: {
                didLearnTileGestures = true
                endEditing()
                past = .pickDate(project, UUID())
            },
            name: project.name
        ) {
            ProjectTile(project: project, summary: model.summary(for: project))
                .accessibilityIdentifier("tile-\(project.name)")
                .onTapGesture {
                    // A tile being put down is not a tap.
                    guard !reorder.isActive else { return }
                    // A tile swiped open closes on the next tap instead of logging.
                    guard swipedOpen == nil else { return closeSwiped() }
                    // A box in the tray may be typing: the keyboard goes before the tray changes,
                    // or the sheet and the keyboard re-lay each other out without end.
                    endEditing()
                    model.tap(project)
                }
                // Touch and hold lifts the tile; it follows the finger and the others make room.
                .gesture(HoldToDrag(onBegan: { finger in
                    closeSwiped()
                    reorder.begin(project.id, in: model.projects.map(\.id), finger: finger)
                }, onMoved: { reorder.move(finger: $0) }, onEnded: { reorder.end() }))
                .accessibilityAction(named: Text("History & statistics")) { detailProject = project }
                .accessibilityAction(named: Text("Log a past entry")) { past = .pickDate(project, UUID()) }
                .accessibilityAction(named: Text("Edit")) { editorTarget = .edit(project) }
                .accessibilityAction(named: Text("Move earlier")) { move(project, by: -1) }
                .accessibilityAction(named: Text("Move later")) { move(project, by: 1) }
        }
        // The held tile's place stays in the grid, empty: its copy floats over it.
        .opacity(reorder.dragging == project.id ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("grid")) } action: { reorder.frames[project.id] = $0 }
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
    case past(PastStep)

    var id: String {
        switch self {
        case .past(let step): step.id
        case .tray: "tray"
        case .required(let project): "required-\(project.id.uuidString)"
        case .editor(let target): "editor-\(target.id)"
        }
    }
}

/// What the project editor sheet is for: a new project, or VoiceOver's "Edit" on a tile. (The
/// project detail screen offers the same editor.)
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

/// The steps of a tile's "Log past", each a sheet.
private enum PastStep: Identifiable {
    /// With a token of its own: asked for again while its sheet is still closing, it is a new
    /// sheet, not the one on its way out (which would never come back).
    case pickDate(Project, UUID)
    case required(Project, LocalDay)
    case entry(Entry)

    var id: String {
        switch self {
        case .pickDate(let project, let token): "past-date-\(project.id.uuidString)-\(token.uuidString)"
        case .required(let project, let day): "past-required-\(project.id.uuidString)-\(day.key)"
        case .entry(let entry): "past-entry-\(entry.id)"
        }
    }
}
