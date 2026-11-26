import Foundation

/// The one-line summary on the right of a history row.
public enum EntrySummaryText {
    /// Filled values in field order, joined with " · ". Text fields and unset fields are left out.
    /// Examples: "Medium · Medicine · Late night", "68 元", "1h 30m", "7/10". A boolean shows the
    /// field name when true and "name: `noWord`" when false (the caller passes the localized word).
    /// Option labels are looked up by id, so a soft-removed option still shows its label. Fields
    /// that were disabled later still show: the entry did record them.
    @MainActor
    public static func summary(for entry: Entry, noWord: String, locale: Locale = .current) -> String {
        let values = entry.values ?? []
        let fields = (entry.project?.fields ?? []).sorted { $0.sortIndex < $1.sortIndex }
        return fields.compactMap { field -> String? in
            guard let value = values.first(where: { $0.field?.id == field.id }) else { return nil }
            return part(for: value, field: field, noWord: noWord, locale: locale)
        }
        .joined(separator: " · ")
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
            return "\(text) \(unit)"
        case .count:
            return value.number.map { NumberParsing.format($0, decimals: 0, locale: locale) }
        case .rating:
            return value.number.map { "\(NumberParsing.format($0, decimals: 0, locale: locale))/\(field.ratingMax)" }
        case .duration:
            return value.number.map { duration(minutes: $0, locale: locale) }
        case .scale, .singleChoice, .multiTag:
            let labels = value.optionIDs.compactMap { id in field.options.first { $0.id == id }?.label }
            return labels.isEmpty ? nil : labels.joined(separator: ", ")
        }
    }

    private static func duration(minutes: Double, locale: Locale) -> String {
        let total = max(0, Int(minutes.rounded()))
        let allowed: Set<Duration.UnitsFormatStyle.Unit> =
            total < 60 ? [.minutes] : total % 60 == 0 ? [.hours] : [.hours, .minutes]
        return Duration.seconds(total * 60)
            .formatted(.units(allowed: allowed, width: .narrow, zeroValueUnits: .show(length: 1)).locale(locale))
    }
}
