import EventLogCore
import Foundation
import Observation

/// Computes a project's statistics once per page appearance (and after an edit on the detail
/// page), never per render. The models are copied into a value snapshot on the main actor; the
/// numbers are computed off it.
@MainActor @Observable
final class StatisticsLoader {
    private(set) var statistics: ProjectStatistics?
    /// The interval prediction (spec 7.2), computed with the statistics.
    private(set) var prediction: IntervalPrediction?
    /// Bumped by each `load`, so a slow earlier computation never overwrites a newer one.
    @ObservationIgnored private var generation = 0

    /// - Parameter showsTime: `AdvancedFeatures.showsTime`: the hour-of-day chart needs the
    ///   Precise time switch as well as the project's own setting.
    func load(_ project: Project, today: LocalDay, showsTime: Bool, calendar: Calendar = .current) async {
        generation += 1
        let mine = generation
        var snapshot = StatisticsSnapshot(project: project, calendar: calendar)
        snapshot.tracksTime = showsTime
        let firstWeekday = calendar.firstWeekday
        let (result, prediction) = await Task.detached(priority: .userInitiated) {
            (ProjectStatistics.compute(snapshot, today: today, firstWeekday: firstWeekday),
             IntervalPrediction.make(days: snapshot.entries.map(\.day), today: today))
        }.value
        guard mine == generation else { return }
        statistics = result
        self.prediction = prediction
    }
}
