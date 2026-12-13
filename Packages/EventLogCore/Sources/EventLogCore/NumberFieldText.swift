import Foundation

/// The text state behind a number field's text box. Text the user has not edited is never parsed
/// or written, so showing a stored 38.55 as "38.6" (one decimal) cannot round the stored value.
public struct NumberFieldText: Equatable, Sendable {
    /// What the box should do to the stored value.
    public enum Change: Equatable, Sendable {
        case set(Double)
        case clear
        case none
    }

    public private(set) var text: String
    /// True from the first edit until `commit` or `reset`.
    public private(set) var isDirty = false
    private let decimals: Int
    private let locale: Locale

    public init(stored: Double?, decimals: Int, locale: Locale = .current) {
        self.decimals = decimals
        self.locale = locale
        text = Self.display(stored, decimals: decimals, locale: locale)
    }

    /// Edited, non-blank text that is not a number a field can hold. The stored value is unchanged meanwhile, and a
    /// required-fields sheet must not treat the field as filled.
    public var hasInvalidText: Bool {
        isDirty && !Self.isBlank(text) && parsed == nil
    }

    /// Every keystroke: parseable text becomes that number, blank text unsets, junk changes nothing.
    public mutating func userEdited(_ newText: String) -> Change {
        text = newText
        isDirty = true
        return pendingChange()
    }

    /// The "±" key: adds or removes a leading minus sign. It is a user edit like any keystroke
    /// (the box becomes dirty and the result is written the same way).
    public mutating func toggleSign() -> Change {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let minus = locale.minusSign
        let toggled = trimmed.hasPrefix(minus) ? String(trimmed.dropFirst(minus.count))
            : trimmed.hasPrefix("-") ? String(trimmed.dropFirst())
            : minus + trimmed
        return userEdited(toggled)
    }

    /// Focus left or the view went away. Does nothing for text the user did not touch.
    public mutating func commit(stored: Double?) -> Change {
        guard isDirty else { return .none }
        isDirty = false
        let change = pendingChange()
        switch change {
        case .set(let number): text = NumberParsing.format(number, decimals: decimals, locale: locale)
        case .clear: text = ""
        case .none: text = Self.display(stored, decimals: decimals, locale: locale)
        }
        return change
    }

    /// The stored value changed from outside while the box was not being edited.
    public mutating func reset(to stored: Double?) {
        text = Self.display(stored, decimals: decimals, locale: locale)
        isDirty = false
    }

    private func pendingChange() -> Change {
        if Self.isBlank(text) { return .clear }
        if let number = parsed { return .set(number) }
        return .none
    }

    /// The text as a number a field can hold: beyond `FieldValueRange.limit` it is invalid text,
    /// like junk, so nothing is stored that an import would refuse.
    private var parsed: Double? {
        NumberParsing.parse(text, locale: locale).flatMap { abs($0) <= FieldValueRange.limit ? $0 : nil }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func display(_ stored: Double?, decimals: Int, locale: Locale) -> String {
        stored.map { NumberParsing.format($0, decimals: decimals, locale: locale) } ?? ""
    }
}

private extension Locale {
    /// The minus sign `NumberParsing` reads for this locale ("-" in most).
    var minusSign: String {
        let formatter = NumberFormatter()
        formatter.locale = self
        formatter.numberStyle = .decimal
        return formatter.minusSign ?? "-"
    }
}
