import Foundation
import SwiftData

extension ModelContext {
    /// Deletes `model` (and what cascades from it) for good, without ever leaving a pending
    /// deletion in this context that the store refused. The delete is saved through a separate,
    /// short-lived context first; only once the store has accepted it is it mirrored here.
    /// A refused save throws with this context untouched, so the objects screens hold stay valid.
    /// (SwiftData cannot cancel a pending deletion except with `rollback()`, which leaves held
    /// objects' relationships unreadable; see `WriteJournal`.)
    func deleteThroughStore(_ model: any PersistentModel, save: (ModelContext) throws -> Void) throws {
        // The mirrored delete below cascades through this context; everything it will touch must
        // already be loaded here, because the store no longer has those rows by then.
        Self.loadCascade(of: model)
        let scratch = ModelContext(container)
        scratch.autosaveEnabled = false
        scratch.delete(scratch.model(for: model.persistentModelID))
        try save(scratch)
        // The store has it; bring this context in line. If this save fails, the deletion stays
        // pending here, which only repeats what the store already did.
        delete(model)
        try? save(self)
    }

    /// Reads, in this context, every object a delete of `model` cascades to (the delete rules in
    /// `Models.swift`): a project's fields and entries, and their values.
    private static func loadCascade(of model: any PersistentModel) {
        switch model {
        case let project as Project:
            for field in project.fields ?? [] { loadCascade(of: field) }
            for entry in project.entries ?? [] { loadCascade(of: entry) }
        case let field as FieldDefinition:
            for value in field.values ?? [] { _ = value.entry; _ = value.field }
        case let entry as Entry:
            for value in entry.values ?? [] { _ = value.entry; _ = value.field }
        case let value as FieldValue:
            _ = value.entry
            _ = value.field
        default:
            break
        }
    }
}
