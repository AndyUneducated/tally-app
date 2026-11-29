import Testing
import Foundation
import SwiftData
@testable import EventLogCore

private let en = Locale(identifier: "en_US")

@MainActor private struct Fixture {
    let context: ModelContext
    let project: Project
    let projects: ProjectService
    let entries: EntryService

    init() throws {
        let container = try Store.container(inMemory: true)
        context = ModelContext(container)
        projects = ProjectService(context: context)
        entries = EntryService(context: context)
        project = try projects.createProject(name: "Headache")
    }

    @discardableResult
    func field(_ name: String, _ type: FieldType, options: [String] = []) throws -> FieldDefinition {
        let field = try projects.addField(to: project, name: name, type: type)
        for label in options { try projects.addOption(to: field, label: label) }
        return field
    }

    func optionID(_ label: String, in field: FieldDefinition) -> UUID {
        field.options.first { $0.label == label }!.id
    }

    func summary(_ values: [UUID: FieldInput]) throws -> String {
        let entry = try entries.log(project, on: nil, values: values)
        return EntrySummaryText.summary(for: entry, noWord: "No", locale: en).replacingOccurrences(of: "\u{2060}", with: "")
    }
}

@Test @MainActor func summaryJoinsFilledFieldsInOrderAndSkipsUnset() throws {
    let fx = try Fixture()
    let severity = try fx.field("Severity", .scale, options: ["Mild", "Medium", "Severe"])
    let medicine = try fx.field("Medicine", .boolean)
    let triggers = try fx.field("Triggers", .multiTag, options: ["Late night", "Stress"])
    let notes = try fx.field("Notes", .text)
    try fx.field("Pain", .rating)   // left unset

    let all = try fx.summary([
        severity.id: .options([fx.optionID("Medium", in: severity)]),
        medicine.id: .bool(true),
        triggers.id: .options([fx.optionID("Late night", in: triggers)]),
        notes.id: .text("slept late"),
    ])
    #expect(all == "Medium\u{00A0}·\u{00A0}Medicine\u{00A0}·\u{00A0}Late night")

    #expect(try fx.summary([medicine.id: .bool(false)]) == "Medicine: No")
    #expect(try fx.summary([:]) == "")
}

@Test @MainActor func summaryShowsRemovedOptionLabel() throws {
    let fx = try Fixture()
    let severity = try fx.field("Severity", .scale, options: ["Mild", "Medium", "Severe"])
    let triggers = try fx.field("Triggers", .multiTag, options: ["Late night", "Stress"])
    let medium = fx.optionID("Medium", in: severity)
    let stress = fx.optionID("Stress", in: triggers)
    let entry = try fx.entries.log(fx.project, on: nil, values: [
        severity.id: .options([medium]), triggers.id: .options([stress]),
    ])
    // Removing a level that comes before others must not shift which label the entry shows.
    try fx.projects.removeOption(fx.optionID("Mild", in: severity), from: severity)
    try fx.projects.removeOption(medium, from: severity)
    try fx.projects.removeOption(stress, from: triggers)
    #expect(EntrySummaryText.summary(for: entry, noWord: "No", locale: en).replacingOccurrences(of: "\u{2060}", with: "") == "Medium\u{00A0}·\u{00A0}Stress")
}

@Test @MainActor func summaryFormatsNumberUnitAndDuration() throws {
    let fx = try Fixture()
    let price = try fx.field("Price", .number)
    price.unit = "元"; price.decimals = 0
    let lasted = try fx.field("Lasted", .duration)
    let pills = try fx.field("Pills", .count)
    let pain = try fx.field("Pain", .rating)
    pain.ratingMax = 10
    let temperature = try fx.field("Temperature", .number)
    temperature.decimals = 1

    #expect(try fx.summary([price.id: .number(68)]) == "68\u{00A0}元")
    #expect(try fx.summary([lasted.id: .number(90)]) == "1h 30m")
    #expect(try fx.summary([lasted.id: .number(120)]) == "2h")
    #expect(try fx.summary([lasted.id: .number(45)]) == "45m")
    #expect(try fx.summary([pills.id: .number(3)]) == "3")
    #expect(try fx.summary([pain.id: .number(7)]) == "7/10")
    #expect(try fx.summary([temperature.id: .number(38.55)]) == "38.6")
}

/// U11: a separator is glued to the values on both sides (no-break spaces), so a wrapped summary
/// never ends or starts a line with "·"; lines break only at spaces inside a value.
@Test @MainActor func separatorsAreGluedToBothNeighbours() throws {
    let fx = try Fixture()
    let severity = try fx.field("Severity", .scale, options: ["Severe"])
    let medicine = try fx.field("Took medicine", .boolean)
    let pain = try fx.field("Pain", .rating)
    let entry = try fx.entries.log(fx.project, on: nil, values: [
        severity.id: .options([fx.optionID("Severe", in: severity)]),
        medicine.id: .bool(true),
        pain.id: .number(7),
    ])
    let parts = EntrySummaryText.parts(for: entry, noWord: "No", locale: en)
    #expect(parts.map { $0.replacingOccurrences(of: "\u{2060}", with: "") } == ["Severe", "Took medicine", "7/5"])
    let text = EntrySummaryText.summary(for: entry, noWord: "No", locale: en)
    #expect(text == parts.joined(separator: EntrySummaryText.separator))
    // Every breakable space sits inside a value, never next to a separator.
    for range in text.ranges(of: " ") {
        #expect(text[..<range.lowerBound].last != "·")
        #expect(text[range.upperBound...].first != "·")
    }
    #expect(!text.hasPrefix("·") && !text.hasSuffix("·"))
}

@Test @MainActor func entryWithNoValuesHasNoParts() throws {
    let fx = try Fixture()
    try fx.field("Notes", .text)
    let entry = try fx.entries.log(fx.project, on: nil, values: [:])
    #expect(EntrySummaryText.parts(for: entry, noWord: "No", locale: en).isEmpty)
    #expect(EntrySummaryText.summary(for: entry, noWord: "No", locale: en).isEmpty)
}

/// A number never wraps away from its unit or its own digits ("30分", "7/10", "38.5"): Chinese
/// text may break before any ideograph, so digits are tied to their neighbours with U+2060.
@Test func numbersStayGluedToTheirUnits() {
    #expect(EntrySummaryText.glued("30分") == "3\u{2060}0\u{2060}分")
    #expect(EntrySummaryText.glued("1小时 30分") == "1\u{2060}小时 3\u{2060}0\u{2060}分")
    #expect(EntrySummaryText.glued("7/10") == "7\u{2060}/\u{2060}1\u{2060}0")
    #expect(EntrySummaryText.glued("Took medicine") == "Took medicine", "words still wrap at spaces")
    #expect(EntrySummaryText.glued("吃药") == "吃药")
}
