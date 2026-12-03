import Foundation
import SwiftData

/// An option as the editor shows it. A persisted option the user removes stays in the list, flagged,
/// so a scale keeps every level's position until the draft is applied.
public struct DraftOption: Identifiable, Equatable {
    public var id: UUID
    public var label: String
    public var isRemoved: Bool
    public let isPersisted: Bool
}

/// A field as the editor shows it: plain values, no model objects.
public struct DraftField: Identifiable, Equatable {
    public let id: UUID
    public let isPersisted: Bool
    /// Captured when the draft was made; a field with data keeps its type.
    public let hasData: Bool
    /// How many entries have a value for this field (captured with `hasData`): what deleting it
    /// would erase, for the confirmation.
    public let entryCount: Int
    public var name: String
    public private(set) var type: FieldType
    public var isRequired = false
    public var isDisabled = false
    public var unit = ""
    public var decimals = 2
    /// 5 or 10. Locked once the field has data, like the type: changing it would rescale history.
    public private(set) var ratingMax = 5
    public private(set) var options: [DraftOption] = []

    /// A new field, not yet in the store.
    public init(name: String, type: FieldType) {
        id = UUID()
        isPersisted = false
        hasData = false
        entryCount = 0
        self.name = name
        self.type = type
    }

    init(_ field: FieldDefinition, hasData: Bool) {
        id = field.id
        isPersisted = true
        self.hasData = hasData
        entryCount = hasData ? (field.values ?? []).count : 0
        name = field.name
        type = field.type
        isRequired = field.isRequired
        isDisabled = field.isDisabled
        unit = field.unit ?? ""
        decimals = field.decimals
        ratingMax = field.ratingMax
        options = field.options.map { DraftOption(id: $0.id, label: $0.label, isRemoved: $0.isRemoved, isPersisted: true) }
    }

    public var canChangeType: Bool { !hasData }
    public var canChangeRatingMax: Bool { !hasData }
    public var usesOptions: Bool { type == .scale || type == .singleChoice || type == .multiTag }
    /// Entries store the option's id, never its position, so any order can change at any time:
    /// a past entry keeps its option. A scale's levels are read from the current order, so moving
    /// one changes the level its entries count as in statistics, which is what reordering means.
    public var canReorderOptions: Bool { usesOptions }
    public var liveOptions: [DraftOption] { options.filter { !$0.isRemoved } }

    /// False (and no change) when the field has data.
    @discardableResult
    public mutating func setType(_ new: FieldType) -> Bool {
        guard canChangeType else { return false }
        type = new
        return true
    }

    /// False (and no change) when the field has data.
    @discardableResult
    public mutating func setRatingMax(_ new: Int) -> Bool {
        guard canChangeRatingMax else { return false }
        ratingMax = new
        return true
    }

    /// A blank or already-present label changes nothing; a removed label is restored.
    @discardableResult
    public mutating func addOption(label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let index = options.firstIndex(where: { sameLabel($0.label, trimmed) }) {
            guard options[index].isRemoved else { return false }
            options[index].isRemoved = false
            return true
        }
        options.append(DraftOption(id: UUID(), label: trimmed, isRemoved: false, isPersisted: false))
        return true
    }

    /// False (and no change) for a blank label or one another live option already has.
    @discardableResult
    public mutating func renameOption(id: UUID, to label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = options.firstIndex(where: { $0.id == id && !$0.isRemoved }),
              !options.contains(where: { $0.id != id && !$0.isRemoved && sameLabel($0.label, trimmed) })
        else { return false }
        options[index].label = trimmed
        return true
    }

    /// An option not in the store yet is dropped; a stored one is flagged and removed when applied
    /// (the service soft-removes it if history uses it, or if this is a scale with data).
    public mutating func removeOption(id: UUID) {
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        if options[index].isPersisted { options[index].isRemoved = true } else { options.remove(at: index) }
    }

    /// Offsets are positions among `liveOptions`. Does nothing unless `canReorderOptions`.
    public mutating func moveOptions(fromOffsets: IndexSet, toOffset: Int) {
        guard canReorderOptions else { return }
        var live = liveOptions
        move(&live, fromOffsets: fromOffsets, toOffset: toOffset)
        var next = live.makeIterator()
        for index in options.indices where !options[index].isRemoved { options[index] = next.next()! }
    }

    private func sameLabel(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
}

func move<T>(_ array: inout [T], fromOffsets: IndexSet, toOffset: Int) {
    let moving = fromOffsets.map { array[$0] }
    let before = fromOffsets.filter { $0 < toOffset }.count
    for index in fromOffsets.reversed() { array.remove(at: index) }
    array.insert(contentsOf: moving, at: toOffset - before)
}
