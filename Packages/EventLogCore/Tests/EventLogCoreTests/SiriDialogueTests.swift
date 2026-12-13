import Foundation
import SwiftData
import Testing
@testable import EventLogCore

@MainActor private struct DialogueFixture {
    let context: ModelContext
    let projects: ProjectService
    let entries: EntryService
    let project: Project

    init() throws {
        context = ModelContext(try Store.container(inMemory: true))
        projects = ProjectService(context: context)
        entries = EntryService(context: context)
        project = try projects.createProject(name: "Pain")
    }

    @discardableResult
    func required(_ name: String, _ type: FieldType, options: [String] = []) throws -> FieldDefinition {
        let field = try projects.addField(to: project, name: name, type: type)
        field.isRequired = true
        field.options = options.map { FieldOption(label: $0) }
        try context.save()
        return field
    }

    func entryCount() throws -> Int { try context.fetchCount(FetchDescriptor<Entry>()) }

    func steps() -> [AskStep] {
        if case .ask(let steps) = SiriDialogue.plan(for: project, service: entries) { return steps }
        return []
    }
}

@Test @MainActor func planIsLogDirectlyWithoutRequiredFields() throws {
    let fx = try DialogueFixture()
    #expect(SiriDialogue.plan(for: fx.project, service: fx.entries) == .logDirectly)
}

@Test @MainActor func planAsksRequiredAskableFieldsInOrderAndSkipsOptionalOnes() throws {
    let fx = try DialogueFixture()
    let level = try fx.required("Level", .rating)
    _ = try fx.projects.addField(to: fx.project, name: "Note", type: .text)   // optional
    let kind = try fx.required("Kind", .singleChoice, options: ["Dull", "Sharp"])
    let took = try fx.required("Took pill", .boolean)
    let steps = fx.steps()
    #expect(steps.map(\.fieldID) == [level.id, kind.id, took.id])
    #expect(steps[0].kind == .rating(max: 5))
    #expect(steps[2].kind == .boolean)
}

@Test @MainActor func planRefusesMultiTagAndDurationAndEmptyChoices() throws {
    for (type, name): (FieldType, String) in [(.multiTag, "Tags"), (.duration, "Length"), (.singleChoice, "Empty")] {
        let fx = try DialogueFixture()
        try fx.required("Level", .rating)
        try fx.required(name, type)
        #expect(SiriDialogue.plan(for: fx.project, service: fx.entries) == .refuse(fieldName: name))
    }
}

@Test @MainActor func disabledFieldsAndRemovedOptionsAreNotAsked() throws {
    let fx = try DialogueFixture()
    let kind = try fx.required("Kind", .singleChoice, options: ["Dull", "Sharp"])
    kind.options[0].isRemoved = true
    let hidden = try fx.required("Hidden", .multiTag)
    hidden.isDisabled = true
    let steps = fx.steps()
    #expect(steps.count == 1)
    #expect(steps[0].kind == .choice([kind.options[1]]))
}

@Test @MainActor func numberAndCountAnswersBeyondTheLimitAreRefused() throws {
    let fx = try DialogueFixture()
    let amount = try fx.required("Amount", .number)
    let pills = try fx.required("Pills", .count)
    var dialogue = SiriDialogue(steps: fx.steps())
    #expect(throws: SiriDialogueError.invalid(fieldName: "Amount")) { try dialogue.answer(.number(5e12), field: amount) }
    try dialogue.answer(.number(FieldValueRange.limit), field: amount)
    #expect(throws: SiriDialogueError.invalid(fieldName: "Pills")) { try dialogue.answer(.number(FieldValueRange.limit + 1), field: pills) }
}

@Test @MainActor func ratingAnswersAreValidatedLikeTheApp() throws {
    let fx = try DialogueFixture()
    let level = try fx.required("Level", .rating)
    var dialogue = SiriDialogue(steps: fx.steps())
    for bad in [0.0, 6, 2.5, -1, .nan, .infinity] {
        #expect(throws: SiriDialogueError.invalid(fieldName: "Level")) { try dialogue.answer(.number(bad), field: level) }
    }
    #expect(throws: SiriDialogueError.invalid(fieldName: "Level")) { try dialogue.answer(.text("3"), field: level) }
    #expect(dialogue.values.isEmpty)
    try dialogue.answer(.number(5), field: level)
    #expect(dialogue.isComplete)
}

@Test @MainActor func countNumberTextAndChoiceRules() throws {
    let fx = try DialogueFixture()
    let count = try fx.required("Pills", .count)
    let number = try fx.required("Temp", .number)
    let text = try fx.required("Where", .text)
    let kind = try fx.required("Kind", .singleChoice, options: ["Dull", "Sharp"])
    var d = SiriDialogue(steps: fx.steps())
    #expect(throws: SiriDialogueError.self) { try d.answer(.number(-1), field: count) }
    #expect(throws: SiriDialogueError.self) { try d.answer(.number(1.5), field: count) }
    try d.answer(.number(2), field: count)
    #expect(throws: SiriDialogueError.self) { try d.answer(.number(1e30), field: number) }
    try d.answer(.number(-3.5), field: number)
    #expect(throws: SiriDialogueError.self) { try d.answer(.text("   "), field: text) }
    try d.answer(.text("  left side "), field: text)
    #expect(d.values[text.id] == .text("left side"))
    #expect(throws: SiriDialogueError.self) { try d.answer(.choice("Burning"), field: kind) }
    try d.answer(.choice(" sharp "), field: kind)
    #expect(d.values[kind.id] == .options([kind.options[1].id]))
    #expect(d.isComplete)
}

@Test @MainActor func nothingIsWrittenUntilCompleteAndThenExactlyOneEntry() async throws {
    let fx = try DialogueFixture()
    try fx.required("Level", .rating)
    try fx.required("Took pill", .boolean)
    var asked: [String] = []
    let entry = try await SiriDialogue.run(project: fx.project, service: fx.entries) { step, _ in
        asked.append(step.fieldName)
        #expect((try? fx.entryCount()) == 0, "nothing saved while asking")
        return step.kind == .boolean ? .bool(true) : .number(4)
    }
    #expect(asked == ["Level", "Took pill"])
    #expect(try fx.entryCount() == 1)
    #expect(entry?.values?.count == 2)
}

@Test @MainActor func invalidAnswerIsAskedAgainThenGivesUpWithoutWriting() async throws {
    let fx = try DialogueFixture()
    try fx.required("Level", .rating)
    var flags: [Bool] = []
    let entry = try await SiriDialogue.run(project: fx.project, service: fx.entries) { _, retry in
        flags.append(retry)
        return .number(flags.count < 2 ? 9 : 3)
    }
    #expect(flags == [false, true])
    #expect(entry != nil)

    let other = try DialogueFixture()
    try other.required("Level", .rating)
    var calls = 0
    await #expect(throws: SiriDialogueError.invalid(fieldName: "Level")) {
        _ = try await SiriDialogue.run(project: other.project, service: other.entries) { _, _ in calls += 1; return .number(0) }
    }
    #expect(calls == 3)
    #expect(try other.entryCount() == 0)
}

@Test @MainActor func cancelledDialogueWritesNothing() async throws {
    struct Cancelled: Error {}
    let fx = try DialogueFixture()
    try fx.required("Level", .rating)
    try fx.required("Took pill", .boolean)
    await #expect(throws: Cancelled.self) {
        _ = try await SiriDialogue.run(project: fx.project, service: fx.entries) { step, _ in
            if step.kind == .boolean { throw Cancelled() }
            return .number(2)
        }
    }
    #expect(try fx.entryCount() == 0)
}

@Test @MainActor func runDoesNothingForRefusedOrPlainProjects() async throws {
    let fx = try DialogueFixture()
    #expect(try await SiriDialogue.run(project: fx.project, service: fx.entries) { _, _ in .bool(true) } == nil)
    try fx.required("Tags", .multiTag)
    #expect(try await SiriDialogue.run(project: fx.project, service: fx.entries) { _, _ in .bool(true) } == nil)
    #expect(try fx.entryCount() == 0)
}
