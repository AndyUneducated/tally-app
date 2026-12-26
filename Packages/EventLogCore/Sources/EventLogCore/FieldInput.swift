import Foundation

public enum FieldInput: Hashable, Sendable {
    case number(Double)          // number / count / rating / duration (minutes)
    case bool(Bool)
    case text(String)
    case options([UUID])         // scale / singleChoice: one; multiTag: many
}

extension FieldValue {
    /// What is stored, read as a field of `type`; nil when nothing is.
    func input(for type: FieldType) -> FieldInput? {
        switch type {
        case .number, .count, .rating, .duration: number.map(FieldInput.number)
        case .boolean: bool.map(FieldInput.bool)
        case .text: text.map(FieldInput.text)
        case .scale, .singleChoice, .multiTag: optionIDs.isEmpty ? nil : .options(optionIDs)
        }
    }
}
