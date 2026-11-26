import Foundation

public enum FieldInput: Equatable, Sendable {
    case number(Double)          // number / count / rating / duration (minutes)
    case bool(Bool)
    case text(String)
    case options([UUID])         // scale / singleChoice: one; multiTag: many
}
