#if DEBUG
import EventLogCore
import Foundation
import SwiftData

/// `-seedDemoStats`: one project ("Takeout" / "外卖") with about six months of varied entries and
/// filled details, for the statistics screens. Every field type, a removed option and a disabled
/// field; it tracks time, so the time-of-day chart shows. The same data on every launch (a fixed
/// pseudo-random sequence). Separate from the other seeds, whose projects tests rely on.
extension DemoSeed {
    static let statsProjectName = (en: "Takeout", zh: "外卖")

    static func runStatistics(in context: ModelContext, today: LocalDay = .today(), calendar: Calendar = .current) throws {
        let projects = ProjectService(context: context)
        let entries = EntryService(context: context)
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        func t(_ en: String, _ zh: String) -> String { chinese ? zh : en }
        let name = chinese ? statsProjectName.zh : statsProjectName.en
        guard try !projects.activeProjects().contains(where: { $0.name == name }) else { return }

        let project = try projects.createProject(name: name)
        project.tracksTime = true
        let price = try projects.addField(to: project, name: t("Price", "价格"), type: .number)
        price.unit = chinese ? "元" : "$"
        price.decimals = chinese ? 0 : 2
        let place = try projects.addField(to: project, name: t("Restaurant", "餐厅"), type: .singleChoice)
        let places = try [t("Noodle bar", "面馆"), t("Pizza place", "披萨店"), t("Sushi", "寿司"), t("Old diner", "老餐馆")]
            .map { try projects.addOption(to: place, label: $0) }
        let spice = try projects.addField(to: project, name: t("Spice", "辣度"), type: .scale)
        let levels = try [t("Mild", "微辣"), t("Medium", "中辣"), t("Hot", "特辣")].map { try projects.addOption(to: spice, label: $0) }
        let stars = try projects.addField(to: project, name: t("Rating", "评分"), type: .rating)
        let onTime = try projects.addField(to: project, name: t("On time", "准时"), type: .boolean)
        let tags = try projects.addField(to: project, name: t("Tags", "标签"), type: .multiTag)
        let tagOptions = try [t("Lunch", "午饭"), t("Dinner", "晚饭"), t("Late night", "夜宵"), t("Shared", "分享")]
            .map { try projects.addOption(to: tags, label: $0) }
        let wait = try projects.addField(to: project, name: t("Wait", "等待"), type: .duration)
        let dishes = try projects.addField(to: project, name: t("Dishes", "菜数"), type: .count)
        let notes = try projects.addField(to: project, name: t("Notes", "备注"), type: .text)
        let tip = try projects.addField(to: project, name: t("Tip", "小费"), type: .number)
        tip.unit = chinese ? "元" : "$"
        try context.save()

        var random = SeededRandom(seed: 7)
        let start = today.addingMonths(-6).ordinal + today.day - 1   // about six months back
        var dayOrdinal = start
        while dayOrdinal <= today.ordinal - 1 {
            let day = LocalDay(ordinal: dayOrdinal)
            let repeats = random.next(100) < 12 ? 2 : 1
            for _ in 0..<repeats {
                let hour = [12, 12, 13, 19, 19, 20, 21, 23][random.next(8)]
                let shop = random.next(10) < 1 ? 3 : random.next(3)
                var values: [UUID: FieldInput] = [:]
                if random.next(10) < 9 {
                    let base = [14.0, 22.0, 31.0, 18.0][shop]
                    values[price.id] = .number((base + Double(random.next(900)) / 100).rounded(toPlaces: chinese ? 0 : 2))
                }
                if random.next(10) < 8 { values[place.id] = .options([places[shop].id]) }
                if random.next(10) < 6 { values[spice.id] = .options([levels[random.next(3)].id]) }
                if random.next(10) < 7 { values[stars.id] = .number(Double(2 + random.next(4))) }
                if random.next(10) < 7 { values[onTime.id] = .bool(random.next(10) < 7) }
                let chosen = tagOptions.filter { _ in random.next(10) < 3 }
                    + [hour >= 22 ? tagOptions[2] : hour >= 17 ? tagOptions[1] : tagOptions[0]]
                values[tags.id] = .options(Array(Set(chosen.map(\.id))))
                if random.next(10) < 5 { values[wait.id] = .number(Double(15 + random.next(40))) }
                if random.next(10) < 5 { values[dishes.id] = .number(Double(1 + random.next(4))) }
                if random.next(10) < 2 { values[notes.id] = .text(t("Good", "不错")) }
                if random.next(10) < 3 { values[tip.id] = .number(Double(1 + random.next(4))) }
                let instant = calendar.date(from: DateComponents(
                    year: day.year, month: day.month, day: day.day, hour: hour, minute: random.next(60))) ?? .now
                try entries.log(project, on: nil, values: values, now: instant, calendar: calendar)
            }
            dayOrdinal += 1 + [0, 1, 1, 2, 2, 3, 4, 6][random.next(8)]
        }
        // History keeps the label of an option that is gone, and a disabled detail's numbers.
        try projects.removeOption(places[3].id, from: place)
        tip.isDisabled = true
        try context.save()
    }
}

/// A small deterministic generator (an LCG), so the demo data is the same on every launch.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// 0 ..< `bound`.
    mutating func next(_ bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(bound))
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded() / scale
    }
}
#endif
