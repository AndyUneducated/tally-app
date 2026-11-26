import Foundation

public enum FieldType: String, Codable, CaseIterable, Sendable {
    case number, count, scale, rating, boolean, singleChoice, multiTag, duration, text

    /// Filled by typing: a sheet that opens on such a field can put the keyboard up at once.
    public var takesKeyboardInput: Bool { self == .number || self == .text }
}

public struct FieldOption: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    /// Soft delete: history can still display the label.
    public var isRemoved: Bool

    public init(id: UUID = UUID(), label: String, isRemoved: Bool = false) {
        self.id = id
        self.label = label
        self.isRemoved = isRemoved
    }
}
