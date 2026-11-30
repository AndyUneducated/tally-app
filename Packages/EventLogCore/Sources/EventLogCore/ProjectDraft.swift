import Foundation
import SwiftData

/// Everything the project editor changes, held in memory. Nothing reaches the store until `apply`,
/// so cancelling (dropping the draft) leaves no trace; for an existing project, `apply` goes
/// through `ProjectService`, so its rules (locked types, undeletable fields with data, soft-removed
/// options) hold.
@MainActor
public struct ProjectDraft {
    public var name = ""
    public var colorIndex: Int
    public var symbolName: String?
    /// Advanced options (spec 7.2). The editor shows them only while their global switch is on;
    /// an untouched value is never written, so turning a switch off keeps what is stored.
    public var tracksTime = false
    public var predictsNext = false
    public var remindsWhenOverdue = false
    public private(set) var fields: [DraftField] = []
    /// nil for a new project.
    public let project: Project?
    /// Fields removed in the editor (applied in `ProjectDraft+Apply.swift`).
    private(set) var removedFieldIDs: [UUID] = []
    private var baseline: State!

    private struct State: Equatable {
        var name: String
        var colorIndex: Int
        var symbolName: String?
        var advanced: [Bool]
        var fields: [DraftField]
        var removedFieldIDs: [UUID]
    }

    private var state: State {
        State(name: name, colorIndex: colorIndex, symbolName: symbolName,
              advanced: [tracksTime, predictsNext, remindsWhenOverdue], fields: fields, removedFieldIDs: removedFieldIDs)
    }

    /// True once anything differs from what the editor opened with.
    public var isDirty: Bool { state != baseline }

    /// A new project. `suggestedColorIndex` is what `ProjectService.suggestedColorIndex()` returns.
    public init(suggestedColorIndex: Int) {
        colorIndex = suggestedColorIndex
        project = nil
        baseline = state
    }

    /// Edits `project`; fields stay in their stored order, disabled ones included.
    public init(project: Project, service: ProjectService) {
        self.project = project
        name = project.name
        colorIndex = project.colorIndex
        symbolName = project.symbolName
        tracksTime = project.tracksTime
        predictsNext = project.predictsNext
        remindsWhenOverdue = project.remindsWhenOverdue
        fields = (project.fields ?? [])
            .sorted { $0.sortIndex < $1.sortIndex }
            .map { DraftField($0, hasData: service.hasData($0)) }
        baseline = state
    }

    /// A name, and a name on every field.
    public var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && fields.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Appends a field; nil for a blank name.
    @discardableResult
    public mutating func addField(name: String, type: FieldType) -> DraftField? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let field = DraftField(name: trimmed, type: type)
        fields.append(field)
        return field
    }

    /// Replaces the field with the same id.
    public mutating func update(_ field: DraftField) {
        guard let index = fields.firstIndex(where: { $0.id == field.id }) else { return }
        fields[index] = field
    }

    /// False (and no change) for a field with data: disable it instead.
    @discardableResult
    public mutating func removeField(id: UUID) -> Bool {
        guard let index = fields.firstIndex(where: { $0.id == id }), fields[index].canDelete else { return false }
        if fields[index].isPersisted { removedFieldIDs.append(id) }
        fields.remove(at: index)
        return true
    }

    public mutating func moveFields(fromOffsets: IndexSet, toOffset: Int) {
        move(&fields, fromOffsets: fromOffsets, toOffset: toOffset)
    }
}
