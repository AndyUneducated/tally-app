import Charts
import EventLogCore
import SwiftUI

/// Bars of entries per period (weeks or months), in the project color. Axis labels are muted and
/// monospaced; the y axis shows whole counts only.
struct PeriodBarChart: View {
    enum Period { case week, month }

    let buckets: [CountBucket]
    let period: Period
    let color: Color
    var height: CGFloat = 150

    @ScaledMetric(relativeTo: .caption2) private var scaledHeight: CGFloat = 1

    var body: some View {
        Chart(buckets, id: \.start) { bucket in
            BarMark(
                x: .value("Period", StatisticsFormat.date(bucket.start), unit: period == .week ? .weekOfYear : .month),
                y: .value("Entries", bucket.count),
                width: .ratio(0.62))
            .foregroundStyle(color)
            .cornerRadius(2)
            .accessibilityLabel(Text(verbatim: label(bucket.start)))
            .accessibilityValue(Text("stats.entries \(bucket.count)"))
        }
        .chartXAxis {
            AxisMarks(values: labelledDates) { _ in
                AxisValueLabel(format: period == .week ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated),
                               centered: true)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .chartYAxis { CountAxis.marks }
        .chartYScale(domain: 0...CountAxis.top(buckets.map(\.count)))
        .frame(height: height * max(1, min(scaledHeight, 1.6)))
        // Axis labels stop growing past xxLarge, so they never collide; VoiceOver reads each bar.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Every bar up to six; otherwise every second month or every third week, ending with the latest.
    private var labelledDates: [Date] {
        let step = buckets.count <= 6 ? 1 : (period == .week ? 3 : 2)
        return buckets.enumerated().compactMap { index, bucket in
            (buckets.count - 1 - index) % step == 0 ? StatisticsFormat.date(bucket.start) : nil
        }
    }

    private func label(_ day: LocalDay) -> String {
        period == .week ? StatisticsFormat.shortDate(day) : StatisticsFormat.month(day)
    }
}

/// Bars over fixed categories: weekdays, hours of the day, rating values.
struct CategoryBarChart: View {
    struct Bar: Identifiable {
        let id: String
        /// What VoiceOver reads ("Monday").
        let spoken: String
        let count: Int
    }

    let bars: [Bar]
    let color: Color
    /// Categories that get an axis label; nil labels every bar.
    var labelled: Set<String>?
    var height: CGFloat = 120

    @ScaledMetric(relativeTo: .caption2) private var scaledHeight: CGFloat = 1

    var body: some View {
        Chart(bars) { bar in
            BarMark(x: .value("Category", bar.id), y: .value("Entries", bar.count), width: .ratio(0.62))
                .foregroundStyle(color)
                .cornerRadius(2)
                .accessibilityLabel(Text(verbatim: bar.spoken))
                .accessibilityValue(Text("stats.entries \(bar.count)"))
        }
        .chartXAxis {
            AxisMarks { value in
                if let id = value.as(String.self), labelled?.contains(id) ?? true {
                    AxisValueLabel()
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                }
            }
        }
        .chartYAxis { CountAxis.marks }
        .chartYScale(domain: 0...CountAxis.top(bars.map(\.count)))
        .frame(height: height * max(1, min(scaledHeight, 1.6)))
        // Axis labels stop growing past xxLarge, so they never collide; VoiceOver reads each bar.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The y axis of a count chart: whole numbers on faint grid lines.
enum CountAxis {
    /// The top of the scale: the largest count, at least 1, rounded up to an even number so
    /// the middle grid line stays whole.
    static func top(_ counts: [Int]) -> Int {
        let largest = max(counts.max() ?? 0, 1)
        let step = largest <= 4 ? 2 : largest <= 10 ? 5 : largest <= 40 ? 10 : largest <= 100 ? 25 : 50
        return (largest + step - 1) / step * step
    }

    @AxisContentBuilder static var marks: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3, roundLowerBound: true, roundUpperBound: true)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.tileBorder)
            if let count = value.as(Double.self), count == count.rounded() {
                AxisValueLabel {
                    Text(verbatim: StatisticsFormat.count(Int(count)))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                }
            }
        }
    }
}

/// Weekday bars from the locale's first weekday.
struct WeekdayChart: View {
    let weekdays: [WeekdayCount]
    let color: Color

    var body: some View {
        let calendar = Calendar.current
        CategoryBarChart(
            bars: weekdays.map { day in
                CategoryBarChart.Bar(
                    id: StatisticsFormat.weekday(day.weekday, calendar: calendar),
                    spoken: calendar.standaloneWeekdaySymbols[day.weekday - 1], count: day.count)
            },
            color: color)
    }
}

/// Entries per hour of the day, labelled every six hours.
struct HourChart: View {
    let hours: [Int]
    let color: Color

    var body: some View {
        CategoryBarChart(
            bars: hours.enumerated().map { hour, count in
                CategoryBarChart.Bar(id: StatisticsFormat.count(hour), spoken: Self.hourName(hour), count: count)
            },
            color: color,
            labelled: Set([0, 6, 12, 18].map(StatisticsFormat.count)))
    }

    /// "9 AM" / "上午9时", for VoiceOver.
    static func hourName(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour)) ?? .now
        return date.formatted(.dateTime.hour())
    }
}
