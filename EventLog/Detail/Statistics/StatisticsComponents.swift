import EventLogCore
import SwiftUI

/// A titled block of the statistics page: a small heading above a card.
struct StatSection<Content: View>: View {
    let title: Text
    var subtitle: Text?
    let content: Content

    init(_ title: LocalizedStringKey, subtitle: Text? = nil, @ViewBuilder content: () -> Content) {
        self.title = Text(title)
        self.subtitle = subtitle
        self.content = content()
    }

    /// A title the user wrote (a field name), shown as is.
    init(verbatim title: String, subtitle: Text? = nil, @ViewBuilder content: () -> Content) {
        self.title = Text(verbatim: title)
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    subtitle
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
        }
    }
}

/// One number with its caption under it: "12" / "This month". Only the number itself is
/// monospaced; a unit ("$", "h", "m") stays in the proportional font, and a `.text` value (a
/// date) is proportional throughout, with tabular digits.
struct StatCell: View {
    enum Kind { case number, text }

    let label: LocalizedStringKey
    let value: String
    var kind = Kind.number
    var detail: String?

    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Digits stay glued to their neighbours, so a number never splits across lines.
            Text(styledValue)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(verbatim: detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var styledValue: AttributedString {
        let words = Font.system(size: size, weight: .semibold).monospacedDigit()
        let digits = Font.system(size: size, weight: .semibold, design: .monospaced)
        let text = EntrySummaryText.glued(value)
        guard kind == .number else {
            var whole = AttributedString(text)
            whole.font = words
            return whole
        }
        return NumberRuns.split(text).reduce(into: AttributedString()) { result, run in
            var part = AttributedString(run.text)
            part.font = run.isNumber ? digits : words
            result += part
        }
    }
}

/// Stat cells in rows of `columns` (two at accessibility text sizes).
struct StatGrid<Content: View>: View {
    var columns = 3
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = typeSize.isAccessibilitySize ? min(columns, 2) : columns
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: count),
            alignment: .leading, spacing: 14
        ) { content }
    }
}

/// A label, a thin bar for its share, and the figures ("45% · 9"). Used for choices, tags,
/// levels and yes/no. Stacks at accessibility text sizes.
struct ShareRow: View {
    let label: String
    let count: Int
    let whole: Int
    /// The largest count among the rows; the bar is relative to it.
    let largest: Int
    let color: Color
    var showsPercent = true

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let figures = showsPercent
            ? "\(StatisticsFormat.percent(count, of: whole))\u{00A0}·\u{00A0}\(StatisticsFormat.count(count))"
            : StatisticsFormat.count(count)
        VStack(alignment: .leading, spacing: 4) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                Text(verbatim: label)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(verbatim: figures)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            bar
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: figures))
    }

    private var bar: some View {
        let fraction = largest > 0 ? CGFloat(count) / CGFloat(largest) : 0
        return Capsule()
            .fill(Theme.chipFill)
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: max(fraction > 0 ? 6 : 0, proxy.size.width * fraction))
                }
            }
            .accessibilityHidden(true)
    }
}

/// A short muted sentence where a chart or numbers would be.
struct EmptyNote: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
