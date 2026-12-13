import Foundation

/// The one way durations are written, in summaries and in the duration control:
/// en "1h 30m", zh-Hans "1小时30分".
public enum DurationText {
    /// Whole minutes: under an hour "45m", whole hours "2h", otherwise "1h 30m".
    public static func format(minutes: Double, locale: Locale = .current) -> String {
        // Clamped first: `Int(_:)` traps on a huge or non-finite value (an imported one, say).
        let safe = minutes.isFinite ? min(max(minutes, 0), FieldValueRange.maxDurationMinutes) : 0
        let total = Int(safe.rounded())
        return format(hours: total < 60 ? nil : total / 60, minutes: total % 60 == 0 && total >= 60 ? nil : total % 60, locale: locale)
    }

    /// `nil` leaves that unit out (a wheel item shows only its own unit); zero is shown when given.
    public static func format(hours: Int?, minutes: Int?, locale: Locale = .current) -> String {
        let seconds = (hours ?? 0) * 3600 + (minutes ?? 0) * 60
        var units: Set<Duration.UnitsFormatStyle.Unit> = []
        if hours != nil { units.insert(.hours) }
        if minutes != nil || hours == nil { units.insert(.minutes) }
        let text = Duration.seconds(seconds)
            .formatted(.units(allowed: units, width: .narrow, zeroValueUnits: .show(length: 1)).locale(locale))
        // The narrow Chinese style writes "分钟"; the app's short form is "分".
        return locale.language.languageCode?.identifier == "zh" ? text.replacingOccurrences(of: "分钟", with: "分") : text
    }
}
