#if DEBUG
import EventLogCore
import Foundation
import SwiftData

/// `-seedAdvanced`: turns the three advanced switches on (in the volatile test suite under UI
/// tests) and adds two related projects over about four months: "Coffee" (tracks time, predicts,
/// reminds) and "Poor sleep", which mostly follows a coffee within a day or two, plus "Gym",
/// unrelated. The demo statistics project, if seeded, predicts too. Fixed pseudo-random data.
extension DemoSeed {
    static let advancedNames = (coffee: (en: "Coffee", zh: "咖啡"), sleep: (en: "Poor sleep", zh: "失眠"),
                                gym: (en: "Gym", zh: "健身"))

    static func runAdvanced(in context: ModelContext, defaults: UserDefaults, today: LocalDay = .today(),
                            calendar: Calendar = .current) throws {
        AdvancedFeatures(preciseTime: true, prediction: true, relatedProjects: true).save(to: defaults)
        let projects = ProjectService(context: context)
        let entries = EntryService(context: context)
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        func t(_ pair: (en: String, zh: String)) -> String { chinese ? pair.zh : pair.en }
        let existing = try projects.activeProjects()
        if let stats = existing.first(where: { [statsProjectName.en, statsProjectName.zh].contains($0.name) }) {
            stats.predictsNext = true
        }
        guard !existing.contains(where: { $0.name == t(advancedNames.coffee) }) else { return }

        let coffee = try projects.createProject(name: t(advancedNames.coffee))
        coffee.tracksTime = true
        coffee.predictsNext = true
        coffee.remindsWhenOverdue = true
        let sleep = try projects.createProject(name: t(advancedNames.sleep))
        let gym = try projects.createProject(name: t(advancedNames.gym))
        try context.save()

        var random = SeededRandom(seed: 11)
        func at(_ day: LocalDay, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour,
                                               minute: random.next(60))) ?? .now
        }
        var sleepDue: Set<Int> = []
        for ordinal in (today.ordinal - 120)..<today.ordinal {
            let day = LocalDay(ordinal: ordinal)
            if random.next(10) < 3 {
                try entries.logNow(coffee, now: at(day, [9, 10, 15, 16, 21][random.next(5)]), calendar: calendar)
                if random.next(10) < 7 { sleepDue.insert(ordinal + 1 + random.next(2)) }
            }
            if sleepDue.contains(ordinal) || random.next(100) < 6 {
                try entries.logNow(sleep, now: at(day, 7), calendar: calendar)
            }
            if ordinal % 3 == 0 || random.next(10) < 2 {
                _ = try entries.logPast(gym, on: day)
            }
        }
        // One coffee yesterday without a time, so the history shows both kinds.
        _ = try entries.logPast(coffee, on: today.adding(days: -1))
    }
}
#endif
