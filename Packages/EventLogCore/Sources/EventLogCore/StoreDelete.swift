import Foundation
import os
import SwiftData

private let storeDeleteLogger = Logger(subsystem: "dev.tallyapp.app", category: "store")

extension ModelContext {
    /// Deletes `model` (and what cascades from it) for good, without ever leaving a pending
    /// deletion in this context that the store refused. The delete is saved through a separate,
    /// short-lived context first; only once the store has accepted it is it mirrored here, and
    /// then this whole context is saved (a full save of everything pending in it).
    /// A refused save throws with this context untouched, so the objects screens hold stay valid.
    /// Something already gone is not an error: deleted twice or cascaded away with its project,
    /// it is skipped; removed by another context, the store is already right and this context is
    /// left as it is (its fetches no longer return the object).
    /// (SwiftData cannot cancel a pending deletion except with `rollback()`, which leaves held
    /// objects' relationships unreadable; see `WriteJournal`.)
    func deleteThroughStore<Model: PersistentModel>(_ model: Model, save: (ModelContext) throws -> Void) throws {
        // Deleted and saved already: SwiftData has detached it.
        guard model.modelContext != nil, !model.isDeleted else { return }
        let id = model.persistentModelID
        let scratch = ModelContext(container)
        scratch.autosaveEnabled = false
        // A fetch (unlike `model(for:)`) simply finds nothing when the row is gone.
        let stored = try scratch.fetch(FetchDescriptor<Model>(predicate: #Predicate { $0.persistentModelID == id }))
        guard let row = stored.first else {
            // Removed by another context: the store is already right, and a delete here would
            // cascade into rows that no longer exist (a fatal fault). Leave this context be; its
            // next fetch no longer returns the object.
            return
        }
        // The mirrored delete below cascades through this context; everything it will touch must
        // already be loaded here, because the store no longer has those rows by then.
        Self.loadCascade(of: model)
        scratch.delete(row)
        try save(scratch)
        // The store no longer has it; bring this context in line.
        delete(model)
        do {
            try save(self)
        } catch {
            // The store already accepted the delete; what stays pending here only repeats it.
            storeDeleteLogger.error("Mirroring a delete into the main context failed: \(error)")
        }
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
