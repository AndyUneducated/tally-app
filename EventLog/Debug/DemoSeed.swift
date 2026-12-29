#if DEBUG
import EventLogCore
import Foundation
import SwiftData

/// `-seedDemo`: creates demo projects so the field controls can be tried before the project editor
/// exists. Does nothing for a project whose name is already there, so relaunching never duplicates.
@MainActor
enum DemoSeed {
    /// `-seedManyProjects`: twenty plain projects ("P01" to "P20"), more than a screen holds, for
    /// reordering across a scroll.
    static func runMany(in context: ModelContext) throws {
        let projects = ProjectService(context: context)
        let existing = Set(try projects.activeProjects().map(\.name))
        for index in 1...20 {
            let name = "P" + (index < 10 ? "0" : "") + String(index)
            if !existing.contains(name) { _ = try projects.createProject(name: name) }
        }
        try context.save()
    }

    static func run(in context: ModelContext) throws {
        let projects = ProjectService(context: context)
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        func t(_ en: String, _ zh: String) -> String { chinese ? zh : en }
        let existing = Set(try projects.activeProjects().map(\.name))

        // All nine field types, none required.
        if !existing.contains(t("Headache", "头疼")) {
            let project = try projects.createProject(name: t("Headache", "头疼"))
            project.tracksTime = true
            func add(_ name: String, _ type: FieldType, options: [String] = [], configure: (FieldDefinition) -> Void = { _ in }) throws {
                let field = try projects.addField(to: project, name: name, type: type)
                configure(field)
                for option in options { try projects.addOption(to: field, label: option) }
            }
            try add(t("Severity", "程度"), .scale, options: [t("Mild", "轻"), t("Medium", "中"), t("Severe", "重")])
            try add(t("Triggers", "诱因"), .multiTag, options: [t("Late night", "熬夜"), t("Stress", "压力"), t("Alcohol", "酒精"), t("Weather", "天气")])
            try add(t("Took medicine", "吃药"), .boolean)
            try add(t("Pain", "疼痛"), .rating) { $0.ratingMax = 10 }
            try add(t("Temperature", "体温"), .number) { $0.unit = "°C"; $0.decimals = 1 }
            try add(t("Pills", "药量"), .count)
            try add(t("Lasted", "持续"), .duration)
            try add(t("Where", "部位"), .singleChoice, options: [t("Forehead", "前额"), t("Temple", "太阳穴"), t("Back of head", "后脑")])
            try add(t("Notes", "备注"), .text)
            try context.save()
        }

        // One required field, for the required-fields sheet.
        if !existing.contains(t("Dizzy", "头晕")) {
            let project = try projects.createProject(name: t("Dizzy", "头晕"))
            let level = try projects.addField(to: project, name: t("Severity", "程度"), type: .scale)
            level.isRequired = true
            for option in [t("Mild", "轻"), t("Medium", "中"), t("Severe", "重")] { try projects.addOption(to: level, label: option) }
            try projects.addField(to: project, name: t("Notes", "备注"), type: .text)
            try context.save()
        }

        // One required number field, for the required-fields sheet's number handling.
        if !existing.contains(t("Fever", "发烧")) {
            let project = try projects.createProject(name: t("Fever", "发烧"))
            let temperature = try projects.addField(to: project, name: t("Temperature", "体温"), type: .number)
            temperature.isRequired = true
            temperature.unit = "°C"
            temperature.decimals = 1
            try context.save()
        }
    }

    /// `-seedDemoHistory`: projects logged days ago, so tiles show "3 days ago" and "1 day ago", and one
    /// logged twice today ("Today ×2"): seven projects in all, with "New project" four rows of two.
    /// Separate from `run` because tests rely on the `run` projects starting out never logged.
    static func runHistory(in context: ModelContext) throws {
        let projects = ProjectService(context: context)
        let entries = EntryService(context: context)
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let today = LocalDay.today()
        for (name, daysAgo) in [(chinese ? "跑步" : "Run", 3), (chinese ? "喝水" : "Water", 1),
                                (chinese ? "每周物理治疗课程安排" : "Physical therapy session", 2)] {
            let project = try projects.createProject(name: name)
            _ = try entries.logPast(project, on: today.adding(days: -daysAgo))
        }
        let stretch = try projects.createProject(name: chinese ? "拉伸" : "Stretch")
        _ = try entries.logPast(stretch, on: today)
        _ = try entries.logPast(stretch, on: today)
    }
}
#endif
