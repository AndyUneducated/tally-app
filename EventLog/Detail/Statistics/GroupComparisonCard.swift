import EventLogCore
import SwiftUI

/// "Average Price by Restaurant": a small table of the mean per group, with how many values each
/// mean is over. Only groups that have values are listed (Core leaves the others out).
struct GroupComparisonCard: View {
    let comparison: GroupComparison

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        StatSection(verbatim: String(localized: "stats.averageBy \(comparison.valueField.name) \(comparison.groupField.name)")) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(comparison.rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().overlay(Theme.tileBorder) }
                    rowView(row)
                }
            }
        }
        .accessibilityIdentifier("stats-comparison")
    }

    @ViewBuilder private func rowView(_ row: GroupRow) -> some View {
        let mean = StatisticsFormat.value(row.mean, field: comparison.valueField, isMean: true)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(verbatim: label(row.key))
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: mean)
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("stats.entries \(row.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func label(_ key: GroupKey) -> String {
        switch key {
        case .option(_, let label, _): label
        case .yes: String(localized: "Yes")
        case .no: String(localized: "No")
        }
    }
}
