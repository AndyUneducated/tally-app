import EventLogCore
import SwiftUI

/// One field's statistics by its type (spec 5.2), under its name and sample size. Unset values
/// never count, so the sample size is always stated ("Filled in 20 of 34 entries").
struct FieldStatisticsCard: View {
    let stats: FieldStatistics
    let color: Color

    private var field: StatsField { stats.field }

    var body: some View {
        StatSection(verbatim: field.name, subtitle: Text("stats.filled \(stats.filled) \(stats.total)")) {
            if stats.filled == 0 {
                EmptyNote(text: "No values yet.")
            } else {
                content
            }
        }
        .accessibilityIdentifier("stats-field-\(field.name)")
    }

    @ViewBuilder private var content: some View {
        switch field.type {
        case .number, .count, .duration:
            numericCells
            trend
        case .rating:
            if let numeric = stats.numeric {
                StatGrid(columns: 3) {
                    StatCell(label: "Average", value: "\(StatisticsFormat.decimal(numeric.mean))/\(field.ratingMax)")
                    StatCell(label: "Lowest", value: StatisticsFormat.count(StatisticsText.clampedInt(numeric.min)))
                    StatCell(label: "Highest", value: StatisticsFormat.count(StatisticsText.clampedInt(numeric.max)))
                }
            }
            CategoryBarChart(
                bars: stats.ratingDistribution.enumerated().map { index, count in
                    let value = StatisticsFormat.count(index + 1)
                    return CategoryBarChart.Bar(id: value, spoken: value, count: count)
                },
                color: color,
                labelled: field.ratingMax > 5 ? Set([1, 5, 10].map(StatisticsFormat.count)) : nil,
                height: 100)
            trend
        case .scale:
            shareRows(stats.options, whole: stats.filled)
            if stats.series.count >= 2 {
                caption(levelCaption)
                SeriesChart(points: stats.series, period: stats.seriesPeriod, color: color,
                            label: levelName, levels: field.options.count)
            }
        case .singleChoice:
            shareRows(stats.options, whole: stats.filled)
        case .multiTag:
            shareRows(stats.options, whole: stats.filled)
        case .boolean:
            let rows = [OptionCount(id: UUID(), label: String(localized: "Yes"), isRemoved: false, count: stats.yes),
                        OptionCount(id: UUID(), label: String(localized: "No"), isRemoved: false, count: stats.no)]
            shareRows(rows, whole: stats.filled)
        case .text:
            EmptyNote(text: "Text isn't counted in statistics.")
        }
    }

    @ViewBuilder private var numericCells: some View {
        if let numeric = stats.numeric {
            StatGrid(columns: 2) {
                StatCell(label: "Average", value: StatisticsFormat.value(numeric.mean, field: field, isMean: true))
                StatCell(label: "Total", value: StatisticsFormat.value(numeric.sum, field: field))
                StatCell(label: "Lowest", value: StatisticsFormat.value(numeric.min, field: field))
                StatCell(label: "Highest", value: StatisticsFormat.value(numeric.max, field: field))
            }
        }
    }

    @ViewBuilder private var trend: some View {
        if stats.series.count >= 2 {
            caption(valueCaption)
            SeriesChart(points: stats.series, period: stats.seriesPeriod, color: color,
                        label: { StatisticsFormat.value($0, field: field, isMean: true) })
        }
    }

    private var valueCaption: LocalizedStringKey {
        switch stats.seriesPeriod {
        case .day: "Over time"
        case .week: "Average by week"
        case .month: "Average by month"
        }
    }

    private var levelCaption: LocalizedStringKey {
        switch stats.seriesPeriod {
        case .day: "Average level over time"
        case .week: "Average level by week"
        case .month: "Average level by month"
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(Theme.textMuted)
    }

    @ViewBuilder private func shareRows(_ rows: [OptionCount], whole: Int) -> some View {
        let largest = rows.map(\.count).max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows) { row in
                ShareRow(label: row.label, count: row.count, whole: whole, largest: largest, color: color)
            }
        }
    }

    /// A level's name for the y axis: 1 is the first level.
    private func levelName(_ value: Double) -> String {
        let index = Int(value.rounded()) - 1
        return field.options.indices.contains(index) ? field.options[index].label : ""
    }
}
