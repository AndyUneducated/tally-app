import EventLogCore
import SwiftUI

/// The detail page's prediction (spec 7.2): "Usually every ~N days · next around <date>", from the
/// median gap between distinct days. Shown only while the global switch and the project's
/// "Predict next time" are both on.
struct PredictionCard: View {
    /// nil while it is being computed.
    let prediction: IntervalPrediction?
    let today: LocalDay

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Next time")
                .font(.caption)
                .foregroundStyle(Theme.textMuted)
            switch prediction {
            case .estimate(let e):
                let columns = typeSize.isAccessibilitySize ? 1 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading), count: columns),
                          alignment: .leading, spacing: 12) {
                    StatCell(label: "Usually every", value: String(localized: "prediction.days \(e.usualDays)"))
                    StatCell(label: "Next around", value: Self.dateText(e.nextDay, today: today),
                             detail: e.isOverdue(today: today)
                                ? String(localized: "prediction.overdue \(today.ordinal - e.nextDay.ordinal)") : nil)
                }
                Text("From the median gap between days with entries.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textMuted)
            case .notEnoughData:
                EmptyNote(text: "prediction.notEnough \(IntervalPrediction.minimumDays)")
            case nil:
                Color.clear.frame(height: 44)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail-prediction")
    }

    /// "Dec 6"; with the year when it is not this year's.
    static func dateText(_ day: LocalDay, today: LocalDay) -> String {
        day.year == today.year ? StatisticsFormat.shortDate(day) : StatisticsFormat.fullDate(day)
    }
}
