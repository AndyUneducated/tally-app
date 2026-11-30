import EventLogCore
import SwiftUI

/// "All statistics" (spec 7.1), pushed from the project detail page. Computed once when the page
/// appears; every section reads the same `ProjectStatistics`.
struct StatisticsView: View {
    let project: Project
    let model: HomeModel

    @State private var loader = StatisticsLoader()
    @State private var period = TrendPeriod.month

    enum TrendPeriod: Hashable { case week, month }

    private var color: Color { Theme.projectColor(project.colorIndex) }

    var body: some View {
        ScrollView {
            Group {
                if let statistics = loader.statistics {
                    content(statistics)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Theme.background)
        .navigationTitle("All statistics")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loader.load(project, today: model.today,
                              showsTime: model.advanced.features.showsTime(tracksTime: project.tracksTime))
        }
        .accessibilityIdentifier("statistics-page")
    }

    @ViewBuilder private func content(_ s: ProjectStatistics) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if s.totalEntries == 0 {
                StatSection("Totals") { EmptyNote(text: "Log a few more times to see trends.") }
            } else {
                totals(s)
                intervals(s.intervals)
                trend(s)
                StatSection("Calendar", subtitle: Text("stats.lastWeeks \(ProjectStatistics.heatmapWeeks)")) {
                    HeatmapView(heatmap: s.heatmap, color: color)
                }
                StatSection("By weekday") { WeekdayChart(weekdays: s.weekdays, color: color) }
                if let hours = s.hours {
                    StatSection("Hour of day (current time zone)", subtitle: Text("stats.timed \(hours.reduce(0, +)) \(s.totalEntries)")) {
                        HourChart(hours: hours, color: color)
                    }
                }
                fields(s.fields)
                if !s.comparisons.isEmpty {
                    groupHeading("Comparisons", note: "Averages split by a choice or yes/no detail.")
                    ForEach(s.comparisons) { GroupComparisonCard(comparison: $0) }
                }
            }
        }
    }

    private func totals(_ s: ProjectStatistics) -> some View {
        StatSection("Totals") {
            StatGrid(columns: 3) {
                StatCell(label: "Total entries", value: StatisticsFormat.count(s.totalEntries))
                StatCell(label: "Per week", value: s.perWeek.map { StatisticsText.frequency($0) } ?? "–")
                StatCell(label: "Per month", value: s.perMonth.map { StatisticsText.frequency($0) } ?? "–")
            }
            Text("Since your first entry")
                .font(.caption2)
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity, alignment: .trailing)
            StatGrid(columns: 2) {
                StatCell(label: "First", value: s.firstDay.map(StatisticsFormat.fullDate) ?? "–", kind: .text)
                StatCell(label: "Last", value: s.lastDay.map(StatisticsFormat.fullDate) ?? "–", kind: .text)
            }
        }
        .accessibilityIdentifier("stats-totals")
    }

    private func intervals(_ i: IntervalStatistics) -> some View {
        StatSection("Intervals", subtitle: Text("In days, between days with entries")) {
            if i.hasEnoughData {
                StatGrid(columns: 3) {
                    StatCell(label: "Since last", value: i.sinceLast.map(StatisticsFormat.count) ?? "–")
                    StatCell(label: "Average", value: i.average.map { StatisticsFormat.decimal($0) } ?? "–")
                    StatCell(label: "Median", value: i.median.map { StatisticsFormat.decimal($0) } ?? "–")
                    StatCell(label: "Shortest", value: i.shortest.map(StatisticsFormat.count) ?? "–")
                    StatCell(label: "Longest", value: i.longest.map(StatisticsFormat.count) ?? "–")
                }
            } else {
                StatGrid(columns: 3) {
                    StatCell(label: "Since last", value: i.sinceLast.map(StatisticsFormat.count) ?? "–")
                }
                EmptyNote(text: "Not enough data yet: log on at least two different days.")
            }
        }
        .accessibilityIdentifier("stats-intervals")
    }

    private func trend(_ s: ProjectStatistics) -> some View {
        StatSection("Trend") {
            Picker("Period", selection: $period) {
                Text("Week").tag(TrendPeriod.week)
                Text("Month").tag(TrendPeriod.month)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("stats-trend-period")
            Text(period == .week ? "Entries per week, last 12 weeks" : "Entries per month, last 12 months")
                .font(.caption)
                .foregroundStyle(Theme.textMuted)
            PeriodBarChart(buckets: period == .week ? s.weekly : s.monthly,
                           period: period == .week ? .week : .month, color: color)
                .id(period)
        }
    }

    @ViewBuilder private func fields(_ fields: [FieldStatistics]) -> some View {
        let active = fields.filter { !$0.field.isDisabled }
        let hidden = fields.filter(\.field.isDisabled)
        if !active.isEmpty {
            groupHeading("stats.details", note: nil)
            ForEach(active) { FieldStatisticsCard(stats: $0, color: color) }
        }
        if !hidden.isEmpty {
            groupHeading("Hidden details", note: "Hidden when you log. Their entries still count.")
            ForEach(hidden) { FieldStatisticsCard(stats: $0, color: color) }
        }
    }

    private func groupHeading(_ title: LocalizedStringKey, note: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }
}
