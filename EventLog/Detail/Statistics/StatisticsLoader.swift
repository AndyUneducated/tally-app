import EventLogCore
import Foundation
import Observation

/// Computes a project's statistics once per page appearance (and after an edit on the detail
/// page), never per render. The models are copied into a value snapshot on the main actor; the
/// numbers are computed off it.
@MainActor @Observable
final class StatisticsLoader {
    private(set) var statistics: ProjectStatistics?
    /// Bumped by each `load`, so a slow earlier computation never overwrites a newer one.
    @ObservationIgnored private var generation = 0

    func load(_ project: Project, today: LocalDay, calendar: Calendar = .current) async {
        generation += 1
        let mine = generation
        let snapshot = StatisticsSnapshot(project: project, calendar: calendar)
        let firstWeekday = calendar.firstWeekday
        let result = await Task.detached(priority: .userInitiated) {
            ProjectStatistics.compute(snapshot, today: today, firstWeekday: firstWeekday)
        }.value
        guard mine == generation else { return }
        statistics = result
    }
}
