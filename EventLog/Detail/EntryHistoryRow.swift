import EventLogCore
import SwiftUI

/// One history line: the day (and time of day when the project tracks it) on the left, the
/// filled-in values on the right. At accessibility text sizes the two stack.
struct EntryHistoryRow: View {
    let entry: Entry
    let showsTime: Bool
    let today: LocalDay

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.dateText(for: entry.day, today: today))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                if showsTime, let time = entry.occurredAt {
                    Text(time, format: .dateTime.hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                }
            }
            if typeSize.isAccessibilitySize {
                summary
            } else {
                Spacer(minLength: 8)
                summary.multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var summary: some View {
        // A no-break space before each "·" keeps it on the same line as the value before it.
        Text(verbatim: EntrySummaryText.summary(for: entry, noWord: String(localized: "No"))
            .replacingOccurrences(of: " · ", with: "\u{00A0}· "))
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(4)
    }

    /// "Nov 23" this year, "Nov 23, 2025" otherwise (in the user's language and order).
    static func dateText(for day: LocalDay, today: LocalDay) -> String {
        let date = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
        return day.year == today.year
            ? date.formatted(.dateTime.month().day())
            : date.formatted(.dateTime.year().month().day())
    }
}
