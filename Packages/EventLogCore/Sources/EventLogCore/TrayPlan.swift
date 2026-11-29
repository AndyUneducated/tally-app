import Foundation

/// One active field as the detail tray sees it.
public struct TrayFieldInfo: Equatable, Sendable {
    public let id: UUID
    public let isRequired: Bool

    public init(id: UUID, isRequired: Bool) {
        self.id = id
        self.isRequired = isRequired
    }
}

/// What the detail tray shows for a just-logged entry: the one field the collapsed tray offers
/// and whether it links to all of them.
public struct TrayPlan: Equatable, Sendable {
    /// The first active field that is not required; nil when there is none (no fields, or all
    /// are required and were filled in the required-fields sheet).
    public let quickFieldID: UUID?
    /// Every active field, required ones included.
    public let totalFields: Int

    /// - Parameter activeFields: in the project's field order (`ProjectService.activeFields`).
    public init(activeFields: [TrayFieldInfo]) {
        quickFieldID = activeFields.first { !$0.isRequired }?.id
        totalFields = activeFields.count
    }

    /// Nothing to fill in: the tray is only its title row.
    public var isStrip: Bool { totalFields == 0 }

    /// "All n details" shows when it leads somewhere the quick field does not: more than that one
    /// field, or any field at all when there is no quick field.
    public var showsAllLink: Bool {
        quickFieldID == nil ? totalFields >= 1 : totalFields > 1
    }
}
