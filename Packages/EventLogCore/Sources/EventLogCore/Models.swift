import Foundation
import SwiftData

@Model public final class Project {
    public var id: UUID = UUID()
    public var name: String = ""
    public var colorIndex: Int = 0
    public var symbolName: String? = nil
    public var sortIndex: Int = 0
    public var tracksTime: Bool = false
    /// Shows "next around …" on the detail page (spec 7.2); only while the global switch is on.
    public var predictsNext: Bool = false
    /// A local notification when the predicted day has passed; only with `predictsNext`.
    public var remindsWhenOverdue: Bool = false
    public var isArchived: Bool = false
    public var createdAt: Date = Date.now
    @Relationship(deleteRule: .cascade, inverse: \FieldDefinition.project) public var fields: [FieldDefinition]? = []
    @Relationship(deleteRule: .cascade, inverse: \Entry.project) public var entries: [Entry]? = []

    public init() {}
}

/// A field of a project. A field the project editor removed is first detached (`project == nil`)
/// and deleted right after the editor's save, or at the next launch
/// (`ProjectService.purgeDetachedFields`). Code that enumerates fields other than through a
/// project's `fields` (a fetch of all `FieldDefinition`s) must skip those with `project == nil`.
@Model public final class FieldDefinition {
    public var id: UUID = UUID()
    public var name: String = ""
    public var typeRaw: String = FieldType.text.rawValue
    public var isRequired: Bool = false
    public var isDisabled: Bool = false
    public var sortIndex: Int = 0
    public var unit: String? = nil          // number
    public var decimals: Int = 2            // number
    public var ratingMax: Int = 5           // rating: 5 or 10
    public var options: [FieldOption] = []  // scale (order = level) / singleChoice / multiTag
    public var project: Project? = nil
    @Relationship(deleteRule: .cascade, inverse: \FieldValue.field) public var values: [FieldValue]? = []

    public init() {}

    public var type: FieldType {
        get { FieldType(rawValue: typeRaw) ?? .text }
        set { typeRaw = newValue.rawValue }
    }
}

@Model public final class Entry {
    public var id: UUID = UUID()
    /// `LocalDay.key`; the basis for statistics, fixed at creation and unaffected by time zone changes.
    public var dayKey: Int = 0
    /// Current instant for instant logging; nil for back-filled entries.
    public var occurredAt: Date? = nil
    public var createdAt: Date = Date.now
    public var project: Project? = nil
    @Relationship(deleteRule: .cascade, inverse: \FieldValue.entry) public var values: [FieldValue]? = []

    public init() {}

    public var day: LocalDay { LocalDay(key: dayKey) ?? LocalDay(year: 1970, month: 1, day: 1) }
}

@Model public final class FieldValue {
    public var id: UUID = UUID()
    public var number: Double? = nil        // number / count / rating / duration (minutes)
    public var bool: Bool? = nil            // boolean
    public var text: String? = nil          // text
    public var optionIDs: [UUID] = []       // scale / singleChoice (one) / multiTag (many)
    public var entry: Entry? = nil
    public var field: FieldDefinition? = nil

    public init() {}
}
