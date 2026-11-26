import EventLogCore
import SwiftUI

extension View {
    /// "Delete the project and N entries" confirmation, shared by the detail page and Settings.
    /// Shows while `project` is non-nil; "Delete" calls `onDelete` with it.
    func projectDeleteAlert(_ project: Binding<Project?>, onDelete: @escaping (Project) -> Void) -> some View {
        alert(
            Text("Delete “\(project.wrappedValue?.name ?? "")”?"),
            isPresented: Binding(get: { project.wrappedValue != nil }, set: { if !$0 { project.wrappedValue = nil } }),
            presenting: project.wrappedValue
        ) { target in
            Button("Delete", role: .destructive) { onDelete(target) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text("This will also delete \(target.entries?.count ?? 0) entries. This can't be undone.")
        }
    }
}
