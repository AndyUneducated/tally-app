import Foundation
import SwiftData

extension BackupStore {
    /// Makes the store hold exactly what `backup` holds, in one save: a failure leaves it as it was.
    /// The present data is backed up first (that failing stops the restore), so a restore can be
    /// undone by restoring the `.restore` backup.
    ///
    /// Works in a context of its own; every other context's objects are stale afterwards, so the
    /// app closes its screens first and reads everything again.
    public func restore(_ backup: Backup, into container: ModelContainer, now: Date = .now) throws {
        try restore(backup, into: container, now: now) { try $0.save() }
    }

    func restore(_ backup: Backup, into container: ModelContainer, now: Date = .now, save: (ModelContext) throws -> Void) throws {
        // Opened as a copy: SwiftData may migrate what it opens, and the backup stays as it is.
        let folder = FileManager.default.temporaryDirectory.appending(path: "Restore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "Backup.store")
        try FileManager.default.copyItem(at: backup.url, to: copy)
        let sourceContainer = try Store.container(at: copy)   // a context does not keep its container alive
        defer { withExtendedLifetime(sourceContainer) {} }
        let source = ModelContext(sourceContainer)
        // Never replace the data with a backup that does not read back whole.
        guard try source.fetchCount(FetchDescriptor<Project>()) == backup.projects,
              try source.fetchCount(FetchDescriptor<Entry>()) == backup.entries
        else { throw CocoaError(.fileReadCorruptFile) }

        try make(.restore, now: now)

        let target = ModelContext(container)
        target.autosaveEnabled = false
        for project in try target.fetch(FetchDescriptor<Project>()) { target.delete(project) }
        for field in try target.fetch(FetchDescriptor<FieldDefinition>()) where field.project == nil { target.delete(field) }
        try StoreCopy.copy(from: source, to: target)
        try save(target)
    }
}

/// Copies every row of one store into another, attribute by attribute. `SchemaTests` fails when a
/// model gains an attribute, as a reminder to add it here.
enum StoreCopy {
    static func copy(from source: ModelContext, to target: ModelContext) throws {
        for old in try source.fetch(FetchDescriptor<Project>()) {
            let project = Project()
            project.id = old.id
            project.name = old.name
            project.colorIndex = old.colorIndex
            project.sortIndex = old.sortIndex
            project.tracksTime = old.tracksTime
            project.predictsNext = old.predictsNext
            project.remindsWhenOverdue = old.remindsWhenOverdue
            project.isArchived = old.isArchived
            project.createdAt = old.createdAt
            target.insert(project)

            var fields: [PersistentIdentifier: FieldDefinition] = [:]
            for old in old.fields ?? [] {
                let field = FieldDefinition()
                field.id = old.id
                field.name = old.name
                field.typeRaw = old.typeRaw
                field.isRequired = old.isRequired
                field.isDisabled = old.isDisabled
                field.sortIndex = old.sortIndex
                field.unit = old.unit
                field.decimals = old.decimals
                field.ratingMax = old.ratingMax
                field.options = old.options
                target.insert(field)
                field.project = project
                fields[old.persistentModelID] = field
            }
            for old in old.entries ?? [] {
                let entry = Entry()
                entry.id = old.id
                entry.dayKey = old.dayKey
                entry.occurredAt = old.occurredAt
                entry.createdAt = old.createdAt
                target.insert(entry)
                entry.project = project
                for old in old.values ?? [] {
                    guard let field = old.field.flatMap({ fields[$0.persistentModelID] }) else { continue }
                    let value = FieldValue()
                    value.id = old.id
                    value.number = old.number
                    value.bool = old.bool
                    value.text = old.text
                    value.optionIDs = old.optionIDs
                    target.insert(value)
                    value.entry = entry
                    value.field = field
                }
            }
        }
    }
}
