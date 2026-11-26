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

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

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
                .padding(.bottom, 90)   // room for the toast
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailProject) { PlaceholderPage(title: Text(verbatim: $0.name)) }
            .navigationDestination(isPresented: $showSettings) { PlaceholderPage(title: Text("Settings")) }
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
        .onChange(of: scenePhase) { _, phase in
            // Siri, the widget or a new day may have changed what the tiles show.
            if phase == .active { model.reload() }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(.now, format: .dateTime.month().day().weekday())
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textMuted)
                Text("Today")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            Spacer()
            if !model.projects.isEmpty {
                Button(isEditing ? "Done" : "Edit") { withAnimation { isEditing.toggle() } }
                    .font(.system(size: 15))
                    .padding(.trailing, 8)
                    .accessibilityIdentifier("edit-toggle")
            }
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 32, height: 32)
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
/// the project detail screen will offer the same editor.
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

/// Stands in until the real detail and settings screens exist.
struct PlaceholderPage: View {
    let title: Text

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Text("Coming soon").foregroundStyle(Theme.textMuted)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
