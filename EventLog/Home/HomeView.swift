import EventLogCore
import SwiftData
import SwiftUI

struct HomeView: View {
    let model: HomeModel

    @AppStorage("didLongPress") private var didLongPress = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailProject: Project?
    @State private var editingEntry: Entry?
    @State private var showSettings = false
    @State private var isEditing = false
    @State private var editorTarget: EditorTarget?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Two columns; one at accessibility sizes, where a half-width tile cannot hold large text.
    private var columns: [GridItem] {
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
                .padding(.bottom, typeSize.isAccessibilitySize ? 260 : 90)   // room for the toast, which is taller at large sizes
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailProject) { ProjectDetailView(project: $0, model: model) }
            .navigationDestination(isPresented: $showSettings) { SettingsView(model: model) }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                LogToast(
                    projectName: toast.projectName,
                    onUndo: { withAnimation { model.undo() } },
                    onDetails: { editingEntry = toast.entry; model.dismissToast() })
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast?.entry.id)
        .sheet(item: Binding(get: { model.pendingRequired }, set: { model.pendingRequired = $0 })) { project in
            RequiredFieldsSheet(project: project) { model.completeRequired($0) }
        }
        .sheet(item: $editingEntry, onDismiss: { model.reload() }) { EntrySheet(entry: $0) }
        .sheet(item: $editorTarget) { target in
            switch target {
            case .new: ProjectEditorView(project: nil, model: model)
            case .edit(let project): ProjectEditorView(project: project, model: model)
            }
        }
        .alert("Couldn't save", isPresented: Binding(get: { model.saveFailed }, set: { model.saveFailed = $0 })) {
            Button("OK", role: .cancel) {}
        }
        .onAppear { model.reload() }
        // The toast belongs to the home screen; it must not float over the pages pushed from it.
        .onChange(of: detailProject?.id) { _, id in if id != nil { model.dismissToast() } }
        .onChange(of: showSettings) { _, shown in if shown { model.dismissToast() } }
        .onChange(of: scenePhase) { _, phase in
            // Siri, the widget or a new day may have changed what the tiles show.
            if phase == .active { model.reload() }
        }
    }

    @ScaledMetric(relativeTo: .body) private var gearSize: CGFloat = 32

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(.now, format: .dateTime.month().day().weekday())
                    .scaledFont(13, relativeTo: .footnote)
                    .foregroundStyle(Theme.textMuted)
                Text("Today")
                    .scaledFont(30, weight: .bold, relativeTo: .largeTitle)
                    .foregroundStyle(Theme.textPrimary)
            }
            Spacer()
            if !model.projects.isEmpty {
                Button(isEditing ? "Done" : "Edit") { withAnimation { isEditing.toggle() } }
                    .scaledFont(15, relativeTo: .subheadline)
                    .padding(.trailing, 8)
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
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    @ViewBuilder private var footnote: some View {
        if model.projects.isEmpty {
            Text("Tap + to create your first project")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        } else if !didLongPress {
            Text("Touch and hold a tile for details")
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
                .onTapGesture { model.tap(project) }
                .onLongPressGesture {
                    didLongPress = true
                    detailProject = project
                }
                .accessibilityAction(named: Text("Details")) { detailProject = project }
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
