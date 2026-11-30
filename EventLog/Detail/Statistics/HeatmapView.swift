import EventLogCore
import SwiftUI

/// The last 26 weeks, one column per week (the locale's first weekday on top), one cell per day.
/// Darker cells had more entries; tap a cell to read its day and count.
struct HeatmapView: View {
    let heatmap: Heatmap
    let color: Color

    @State private var selected: LocalDay?
    private let gap: CGFloat = 2

    private var weeks: Int { (heatmap.counts.count + 6) / 7 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            callout
            GeometryReader { proxy in
                let side = cellSide(width: proxy.size.width)
                grid(side: side)
                    .contentShape(.rect)
                    .gesture(SpatialTapGesture().onEnded { select(at: $0.location, side: side) })
            }
            .aspectRatio(CGFloat(weeks) / 7, contentMode: .fit)
            legend
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Calendar"))
        .accessibilityValue(Text("stats.heatmapSummary \(activeDays) \(Self.weeksShown)"))
        .accessibilityIdentifier("stats-heatmap")
    }

    static let weeksShown = ProjectStatistics.heatmapWeeks

    private var activeDays: Int { heatmap.counts.filter { $0 > 0 }.count }

    private func cellSide(width: CGFloat) -> CGFloat {
        max(1, (width - gap * CGFloat(weeks - 1)) / CGFloat(weeks))
    }

    private func grid(side: CGFloat) -> some View {
        HStack(alignment: .top, spacing: gap) {
            ForEach(0..<weeks, id: \.self) { week in
                VStack(spacing: gap) {
                    ForEach(0..<7, id: \.self) { row in
                        cell(index: week * 7 + row, side: side)
                    }
                }
            }
        }
    }

    @ViewBuilder private func cell(index: Int, side: CGFloat) -> some View {
        let day = heatmap.start.adding(days: index)
        if index < heatmap.counts.count {
            let count = heatmap.counts[index]
            RoundedRectangle(cornerRadius: side / 4)
                .fill(count == 0 ? AnyShapeStyle(Theme.chipFill) : AnyShapeStyle(color.opacity(intensity(count))))
                .overlay {
                    if day == selected {
                        RoundedRectangle(cornerRadius: side / 4).stroke(Theme.textPrimary, lineWidth: 1.5)
                    }
                }
                .frame(width: side, height: side)
        } else {
            Color.clear.frame(width: side, height: side)   // after today
        }
    }

    /// Four steps from light to full, relative to the busiest day.
    private func intensity(_ count: Int) -> Double {
        guard heatmap.maxCount > 1 else { return 1 }
        let fraction = Double(count) / Double(heatmap.maxCount)
        return [0.4, 0.6, 0.8, 1][min(3, Int(fraction * 4 - 0.0001))]
    }

    private func select(at point: CGPoint, side: CGFloat) {
        let week = Int(point.x / (side + gap)), row = Int(point.y / (side + gap))
        let index = week * 7 + row
        guard (0..<7).contains(row), heatmap.counts.indices.contains(index) else { return }
        let day = heatmap.start.adding(days: index)
        selected = selected == day ? nil : day
    }

    /// The tapped day ("Nov 3 · 2 entries"), or a hint.
    @ViewBuilder private var callout: some View {
        if let selected {
            HStack(spacing: 0) {
                Text(verbatim: "\(StatisticsFormat.fullDate(selected))\u{00A0}·\u{00A0}")
                Text("stats.entries \(heatmap.count(on: selected))")
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(Theme.textPrimary)
            .accessibilityIdentifier("stats-heatmap-callout")
        } else {
            Text("Tap a day to see its count.")
                .font(.footnote)
                .foregroundStyle(Theme.textMuted)
        }
    }

    /// "Less ▢▢▢▢ More" under the grid.
    private var legend: some View {
        HStack(spacing: 4) {
            Text("Less").font(.caption2).foregroundStyle(Theme.textMuted)
            RoundedRectangle(cornerRadius: 2).fill(Theme.chipFill).frame(width: 10, height: 10)
            ForEach([0.4, 0.6, 0.8, 1], id: \.self) { level in
                RoundedRectangle(cornerRadius: 2).fill(color.opacity(level)).frame(width: 10, height: 10)
            }
            Text("More").font(.caption2).foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityHidden(true)
    }
}
