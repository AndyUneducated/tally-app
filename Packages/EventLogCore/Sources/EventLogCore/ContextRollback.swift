import Foundation
import SwiftData

extension ModelContext {
    /// Discards every unsaved change, safely. After `rollback()` SwiftData keeps the affected
    /// relationships as lazy snapshots; if a second rollback happens before they are read, the next
    /// read crashes (a failed cast of `DefaultStoreSnapshotValueFuture`). Reading every relationship
    /// of every model right after the rollback resolves them. Runs only after a failed save.
    func rollbackResolvingRelationships() {
        rollback()
        do {
            for project in try fetch(FetchDescriptor<Project>()) {
                _ = project.fields?.count
                _ = project.entries?.count
            }
            for field in try fetch(FetchDescriptor<FieldDefinition>()) {
                _ = field.project?.id
                _ = field.values?.count
            }
            for entry in try fetch(FetchDescriptor<Entry>()) {
                _ = entry.project?.id
                _ = entry.values?.count
            }
            for value in try fetch(FetchDescriptor<FieldValue>()) {
                _ = value.entry?.id
                _ = value.field?.id
            }
        } catch {
            // A fetch failing here leaves the rollback in place; nothing more can be done.
        }
    }
}
