import Charts
import EventLogCore
import SwiftUI

/// A field's value over time: a thin line with small points in the project color. Each point is
/// the mean of a day, a week or a month (Core picks by the span of the history).
struct SeriesChart: View {
    let points: [SeriesPoint]
    let period: SeriesPeriod
    let color: Color
    /// Writes a y-axis value ("$25", "1h 30m", "Medium").
    let label: (Double) -> String
    /// A scale: the y axis shows each level (1 … `levels`) by name.
    var levels: Int?

    @ScaledMetric(relativeTo: .caption2) private var scaledHeight: CGFloat = 1

    var body: some View {
        Chart(points, id: \.start) { point in
            let date = StatisticsFormat.date(point.start)
            LineMark(x: .value("Day", date, unit: unit), y: .value("Value", point.value))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.linear)
                .accessibilityLabel(Text(verbatim: period == .month ? StatisticsFormat.month(point.start) : StatisticsFormat.shortDate(point.start)))
                .accessibilityValue(Text(verbatim: label(point.value)))
            if points.count <= 60 {
                PointMark(x: .value("Day", date, unit: unit), y: .value("Value", point.value))
                    .foregroundStyle(color)
                    .symbolSize(14)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: period == .day ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .chartYAxis {
            if let levels {
                AxisMarks(position: .trailing, values: Array(1...max(levels, 1))) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.tileBorder)
                    AxisValueLabel { yLabel(value) }
                }
            } else {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.tileBorder)
                    AxisValueLabel { yLabel(value) }
                }
            }
        }
        .chartYScale(domain: yDomain)
        .frame(height: 130 * max(1, min(scaledHeight, 1.6)))
        // Axis labels stop growing past xxLarge, so they never collide; VoiceOver reads each point.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var unit: Calendar.Component {
        switch period {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
    }

    private func yLabel(_ value: AxisValue) -> some View {
        Text(verbatim: value.as(Double.self).map(label) ?? "")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Theme.textMuted)
    }

    /// Levels: the whole scale. Values: from the lowest to the highest point with a little room,
    /// never a flat zero-height range.
    private var yDomain: ClosedRange<Double> {
        if let levels { return 1...Double(max(levels, 2)) }
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        if low == high { return (low - 1)...(high + 1) }
        let pad = (high - low) * 0.1
        return (low >= 0 && low - pad < 0 ? 0 : low - pad)...(high + pad)
    }
}
