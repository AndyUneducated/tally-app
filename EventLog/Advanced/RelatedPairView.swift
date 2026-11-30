import EventLogCore
import SwiftUI

/// One related pair explained in plain words: the two rates, the ratio, the period counted, and
/// that this is correlation, not causation.
struct RelatedPairView: View {
    let pair: RelatedPair
    let colors: [UUID: Int]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RelatedPairTitle(pair: pair, colors: colors)
                    .font(.headline)
                StatGrid(columns: 3) {
                    StatCell(label: "related.afterLabel \(window)", value: RelatedFormat.percent(pair.conditional),
                             detail: "\(pair.hits) / \(pair.anchors)")
                    StatCell(label: "Usually", value: RelatedFormat.percent(pair.baseline),
                             detail: "\(pair.windowsWithTarget) / \(pair.windows)")
                    StatCell(label: "Ratio", value: RelatedFormat.lift(pair.lift))
                }
                .padding(14)
                .cardBackground()
                VStack(alignment: .leading, spacing: 10) {
                    Text("related.explain.after \(pair.fromName) \(pair.toName) \(window) \(RelatedFormat.percent(pair.conditional)) \(pair.hits) \(pair.anchors)")
                    Text("related.explain.usual \(pair.toName) \(window) \(RelatedFormat.percent(pair.baseline))")
                    Text("related.explain.ratio \(pair.toName) \(pair.fromName) \(String(localized: "related.times \(RelatedFormat.number(pair.lift))"))")
                    Text("related.explain.period \(StatisticsFormat.fullDate(pair.start)) \(pair.fromName)")
                        .foregroundStyle(Theme.textMuted)
                }
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Correlation, not causation").font(.subheadline.weight(.semibold))
                    Text("Both may follow from something else, or happen together by chance.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textMuted)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("related-pair-note")
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle(Text(verbatim: "\(pair.fromName) → \(pair.toName)"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("related-pair")
    }

    /// "2 days" / "2 天".
    private var window: String { String(localized: "related.window \(pair.window)") }
}
