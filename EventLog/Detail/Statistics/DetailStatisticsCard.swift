import EventLogCore
import SwiftUI

/// The detail page's compact analysis: this week, this month, this year and the average interval,
/// then entries per month for the last six months, then the way to all statistics.
struct DetailStatisticsCard: View {
    /// nil while it is being computed.
    let statistics: ProjectStatistics?
    let color: Color
    let showAll: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    static let months = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            numbers
            Divider().overlay(Theme.tileBorder)
            VStack(alignment: .leading, spacing: 8) {
                Text("Entries per month")
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                if let statistics {
                    if statistics.totalEntries == 0 {
                        EmptyNote(text: "Log a few more times to see trends.")
                    } else {
                        PeriodBarChart(buckets: Array(statistics.monthly.suffix(Self.months)), period: .month,
                                       color: color, height: 110)
                    }
                } else {
                    Color.clear.frame(height: 110)
                }
            }
            Divider().overlay(Theme.tileBorder)
            Button(action: showAll) {
                HStack {
                    Text("All statistics")
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textMuted)
                        .accessibilityHidden(true)
                }
                .minimumTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail-all-stats")
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var numbers: some View {
        let s = statistics
        let columns = typeSize.isAccessibilitySize ? 2 : 4
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading), count: columns),
            alignment: .leading, spacing: 14
        ) {
            StatCell(label: "This week", value: s.map { StatisticsFormat.count($0.thisWeek) } ?? " ")
            StatCell(label: "This month", value: s.map { StatisticsFormat.count($0.thisMonth) } ?? " ")
            StatCell(label: "This year", value: s.map { StatisticsFormat.count($0.thisYear) } ?? " ")
            StatCell(label: "Avg. interval (days)", value: interval(s))
        }
        .accessibilityIdentifier("detail-summary")
    }

    private func interval(_ s: ProjectStatistics?) -> String {
        guard let s else { return " " }
        return s.intervals.average.map { StatisticsFormat.decimal($0) } ?? "–"
    }
}
