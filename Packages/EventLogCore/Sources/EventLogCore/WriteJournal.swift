import Foundation
import SwiftData

/// Records what one write changes in a context, so a refused save can be undone precisely while
/// screens keep holding (and reading) the same model objects.
///
/// Why not `ModelContext.rollback()`: after a rollback SwiftData leaves the relationships of the
/// objects it touched as lazy snapshots, and once an earlier write on the same objects has been
/// undone, the next read of a held object crashes (a failed cast of
/// `DefaultStoreSnapshotValueFuture`), even when every relationship is read right after the
/// rollback. Discarded objects also become unusable. So this never rolls back:
/// - an inserted object is unlinked and deleted again (net: nothing; the next save writes nothing);
/// - an edited object gets its values put back (snapshots taken before its first edit);
/// - deletions never sit in a context waiting for a save: they go through the store first
///   (`ModelContext.deleteThroughStore`), or, inside a draft, a field is detached and purged after
///   the draft's save.
/// `HeldReferencesTests` covers every kind of write, including several failures in a row.
@MainActor
final class WriteJournal {
    private var inserted: [any PersistentModel] = []
    private var restores: [ObjectIdentifier: () -> Void] = [:]
    private var restoreOrder: [ObjectIdentifier] = []

    /// `model` was just inserted by this write.
    func inserted(_ model: any PersistentModel) {
        inserted.append(model)
    }

    /// `model` (already in the store) is about to be edited: remember its attributes once.
    func willEdit(_ project: Project) {
        remember(project) { [name = project.name, color = project.colorIndex, symbol = project.symbolName,
                             sort = project.sortIndex, tracksTime = project.tracksTime, archived = project.isArchived,
                             predicts = project.predictsNext, reminds = project.remindsWhenOverdue] in
            if project.name != name { project.name = name }
            if project.colorIndex != color { project.colorIndex = color }
            if project.symbolName != symbol { project.symbolName = symbol }
            if project.sortIndex != sort { project.sortIndex = sort }
            if project.tracksTime != tracksTime { project.tracksTime = tracksTime }
            if project.predictsNext != predicts { project.predictsNext = predicts }
            if project.remindsWhenOverdue != reminds { project.remindsWhenOverdue = reminds }
            if project.isArchived != archived { project.isArchived = archived }
        }
    }

    func willEdit(_ field: FieldDefinition) {
        remember(field) { [name = field.name, type = field.typeRaw, required = field.isRequired, disabled = field.isDisabled,
                           sort = field.sortIndex, unit = field.unit, decimals = field.decimals, max = field.ratingMax,
                           options = field.options, project = field.project] in
            if field.project !== project { field.project = project }
            if field.name != name { field.name = name }
            if field.typeRaw != type { field.typeRaw = type }
            if field.isRequired != required { field.isRequired = required }
            if field.isDisabled != disabled { field.isDisabled = disabled }
            if field.sortIndex != sort { field.sortIndex = sort }
            if field.unit != unit { field.unit = unit }
            if field.decimals != decimals { field.decimals = decimals }
            if field.ratingMax != max { field.ratingMax = max }
            if field.options != options { field.options = options }
        }
    }

    func willEdit(_ entry: Entry) {
        remember(entry) { [day = entry.dayKey, time = entry.occurredAt] in
            if entry.dayKey != day { entry.dayKey = day }
            if entry.occurredAt != time { entry.occurredAt = time }
        }
    }

    func willEdit(_ value: FieldValue) {
        remember(value) { [number = value.number, bool = value.bool, text = value.text, ids = value.optionIDs] in
            if value.number != number { value.number = number }
            if value.bool != bool { value.bool = bool }
            if value.text != text { value.text = text }
            if value.optionIDs != ids { value.optionIDs = ids }
        }
    }

    /// Puts the context back to where it was before the write. See the type's comment.
    func undo(in context: ModelContext) {
        for id in restoreOrder.reversed() { restores[id]?() }
        for model in inserted.reversed() {
            Self.unlink(model)
            context.delete(model)
        }
        context.processPendingChanges()
        inserted = []
        restores = [:]
        restoreOrder = []
    }

    private func remember(_ model: AnyObject, restore: @escaping () -> Void) {
        let id = ObjectIdentifier(model)
        guard restores[id] == nil else { return }
        restores[id] = restore
        restoreOrder.append(id)
    }

    /// Detaches an inserted object from the objects it points at, so their relationship arrays
    /// drop it at once (not only after the next save).
    private static func unlink(_ model: any PersistentModel) {
        switch model {
        case let value as FieldValue:
            value.entry = nil
            value.field = nil
        case let entry as Entry:
            entry.project = nil
        case let field as FieldDefinition:
            field.project = nil
        default:
            break
        }
    }
}
