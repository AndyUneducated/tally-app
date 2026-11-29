import Foundation

/// The one-line summary on the right of a history row.
public enum EntrySummaryText {
    /// " · " with no-break spaces: a separator stays glued to the values on both sides, so a
    /// wrapped summary never starts or ends a line with "·". Lines break only inside a value.
    public static let separator = "\u{00A0}·\u{00A0}"

    /// Filled values in field order. Text fields and unset fields are left out.
    /// Examples: "Medium", "68 元", "1h 30m", "7/10". A boolean shows the field name when true and
    /// "name: `noWord`" when false (the caller passes the localized word). Option labels are looked
    /// up by id, so a soft-removed option still shows its label. Fields that were disabled later
    /// still show: the entry did record them. Empty when the entry has no displayable value.
    @MainActor
    public static func parts(for entry: Entry, noWord: String, locale: Locale = .current) -> [String] {
        let values = entry.values ?? []
        let fields = (entry.project?.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        return fields.compactMap { field -> String? in
            guard let value = values.first(where: { $0.field?.id == field.id }) else { return nil }
            return part(for: value, field: field, noWord: noWord, locale: locale).map(glued)
        }
    }

    /// Ties every digit to the characters next to it with U+2060 (WORD JOINER, invisible and not
    /// spoken), so a number cannot wrap away from its unit or split ("30" / "分", "7/" / "10").
    /// Chinese otherwise allows a break before any ideograph. Spaces still allow a break.
    public static func glued(_ text: String) -> String {
        var result = ""
        var previous: Character?
        for character in text {
            if let previous, !previous.isWhitespace, !character.isWhitespace,
               previous.isNumber || character.isNumber {
                result.append("\u{2060}")
            }
            result.append(character)
            previous = character
        }
        return result
    }

    /// `parts` joined with `separator`.
    @MainActor
    public static func summary(for entry: Entry, noWord: String, locale: Locale = .current) -> String {
        parts(for: entry, noWord: noWord, locale: locale).joined(separator: separator)
    }

    @MainActor
    private static func part(for value: FieldValue, field: FieldDefinition, noWord: String, locale: Locale) -> String? {
        switch field.type {
        case .text:
            return nil
        case .boolean:
            guard let flag = value.bool else { return nil }
            return flag ? field.name : "\(field.name): \(noWord)"
        case .number:
            guard let number = value.number else { return nil }
            let text = NumberParsing.format(number, decimals: field.decimals, locale: locale)
            guard let unit = field.unit, !unit.isEmpty else { return text }
            return "\(text)\u{00A0}\(unit)"   // the unit stays with its number
        case .count:
            return value.number.map { NumberParsing.format($0, decimals: 0, locale: locale) }
        case .rating:
            return value.number.map { "\(NumberParsing.format($0, decimals: 0, locale: locale))/\(field.ratingMax)" }
        case .duration:
            return value.number.map { DurationText.format(minutes: $0, locale: locale) }
        case .scale, .singleChoice, .multiTag:
            let labels = value.optionIDs.compactMap { id in field.options.first { $0.id == id }?.label }
            return labels.isEmpty ? nil : labels.joined(separator: ", ")
        }
    }
}
