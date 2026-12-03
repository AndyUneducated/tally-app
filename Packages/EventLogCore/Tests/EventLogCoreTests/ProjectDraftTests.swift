import Testing
import Foundation
import SwiftData
@testable import EventLogCore

@MainActor private struct Fixture {
    let context: ModelContext
    let service: ProjectService
    let entries: EntryService

    init() throws {
        let container = try Store.container(inMemory: true)
        context = ModelContext(container)
        service = ProjectService(context: context)
        entries = EntryService(context: context)
    }

    func count<T: PersistentModel>(_ type: T.Type) throws -> Int { try context.fetchCount(FetchDescriptor<T>()) }

    func newDraft() throws -> ProjectDraft { ProjectDraft(suggestedColorIndex: try service.suggestedColorIndex()) }

    /// A project with one scale field (levels low/mid/high) that an entry has used, and a number field with no data.
    func projectWithScaleData() throws -> (Project, FieldDefinition, [FieldOption]) {
        let project = try service.createProject(name: "Headache")
        let scale = try service.addField(to: project, name: "Severity", type: .scale)
        let options = [try service.addOption(to: scale, label: "low"),
                       try service.addOption(to: scale, label: "mid"),
                       try service.addOption(to: scale, label: "high")]
        let entry = try entries.logNow(project)
        try entries.setValue(.options([options[1].id]), for: scale, in: entry)
        return (project, scale, options)
    }

    func draft(of project: Project) -> ProjectDraft { ProjectDraft(project: project, service: service) }
}

// MARK: - New project

@Test @MainActor func newProjectIsWrittenOnlyWhenApplied() throws {
    let fx = try Fixture()
    var draft = try fx.newDraft()
    draft.name = "  理发 "
    draft.colorIndex = 4
    let added_price = draft.addField(name: " 价格 ", type: .number)
    var price = try #require(added_price)
    price.unit = "元"
    price.decimals = 0
    price.isRequired = true
    draft.update(price)
    let added_shop = draft.addField(name: "理发店", type: .singleChoice)
    var shop = try #require(added_shop)
    shop.addOption(label: "A店")
    shop.addOption(label: " B店 ")
    draft.update(shop)

    #expect(try fx.count(Project.self) == 0)
    #expect(try fx.count(FieldDefinition.self) == 0)

    let project = try draft.apply(in: fx.context)
    #expect(try fx.count(Project.self) == 1)
    #expect(project.name == "理发")
    #expect(project.colorIndex == 4)
    let fields = fx.service.activeFields(of: project)
    #expect(fields.map(\.name) == ["价格", "理发店"])
    #expect(fields[0].unit == "元")
    #expect(fields[0].decimals == 0)
    #expect(fields[0].isRequired)
    #expect(fields[1].type == .singleChoice)
    #expect(fields[1].options.map(\.label) == ["A店", "B店"])
}

@Test @MainActor func nameOnlyDraftCreatesAProjectWithNoFields() throws {
    let fx = try Fixture()
    var draft = try fx.newDraft()
    #expect(!draft.canSave)
    draft.name = "   "
    #expect(!draft.canSave)
    draft.name = "理发"
    #expect(draft.canSave)
    let project = try draft.apply(in: fx.context)
    #expect(project.name == "理发")
    #expect((project.fields ?? []).isEmpty)
}

@Test @MainActor func suggestedColorFollowsTheServicesChoice() throws {
    let fx = try Fixture()
    #expect(try fx.newDraft().colorIndex == 0)
    try fx.service.createProject(name: "A")
    #expect(try fx.newDraft().colorIndex == 1)
}

@Test @MainActor func cancelLeavesTheStoreUnchanged() throws {
    let fx = try Fixture()
    var draft = try fx.newDraft()
    draft.name = "半途"
    _ = draft.addField(name: "x", type: .multiTag)
    // Cancel: the draft is dropped without being applied.
    #expect(try fx.count(Project.self) == 0)
    #expect(try fx.count(FieldDefinition.self) == 0)
}

@Test @MainActor func editedDraftOfExistingProjectChangesNothingUntilApplied() throws {
    let fx = try Fixture()
    let (project, scale, _) = try fx.projectWithScaleData()
    var draft = fx.draft(of: project)
    draft.name = "Renamed"
    draft.colorIndex = 7
    var field = try #require(draft.fields.first)
    field.name = "Renamed field"
    field.isDisabled = true
    field.addOption(label: "extreme")
    draft.update(field)
    _ = draft.addField(name: "New", type: .text)
    draft.removeField(id: scale.id)   // has data: refused

    #expect(project.name == "Headache")
    #expect(scale.name == "Severity")
    #expect(!scale.isDisabled)
    #expect(scale.options.count == 3)
    #expect((project.fields ?? []).count == 1)
}

@Test @MainActor func applyRenamesRecolorsAndEditsExistingFields() throws {
    let fx = try Fixture()
    let (project, scale, _) = try fx.projectWithScaleData()
    var draft = fx.draft(of: project)
    draft.name = " Migraine "
    draft.colorIndex = 7
    var field = try #require(draft.fields.first)
    field.name = "Level"
    field.isRequired = true
    field.isDisabled = true
    draft.update(field)

    let applied = try draft.apply(in: fx.context)
    #expect(applied === project)
    #expect(project.name == "Migraine")
    #expect(project.colorIndex == 7)
    #expect(scale.name == "Level")
    #expect(scale.isRequired)
    #expect(scale.isDisabled)
    #expect(try fx.count(Project.self) == 1)
}

// MARK: - Fields

@Test @MainActor func fieldWithDataCannotChangeType() throws {
    let fx = try Fixture()
    let (project, scale, _) = try fx.projectWithScaleData()
    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.hasData)
    #expect(field.entryCount == 1)
    #expect(!field.canChangeType)
    do { let result = field.setType(.number); #expect(!result) }
    #expect(field.type == .scale)

    _ = try draft.apply(in: fx.context)
    #expect(scale.type == .scale)
    #expect(try fx.count(FieldDefinition.self) == 1)
}

@Test @MainActor func deletingAFieldWithDataErasesItsValuesButKeepsTheEntries() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let keep = try fx.service.addField(to: project, name: "keep", type: .text)
    let drop = try fx.service.addField(to: project, name: "drop", type: .number)
    for n in 1...3 {
        let entry = try fx.entries.logNow(project)
        try fx.entries.setValue(.text("k\(n)"), for: keep, in: entry)
        if n < 3 { try fx.entries.setValue(.number(Double(n)), for: drop, in: entry) }
    }
    var draft = fx.draft(of: project)
    #expect(draft.fields.first { $0.id == drop.id }?.entryCount == 2)
    do { let result = draft.removeField(id: drop.id); #expect(result) }
    _ = try draft.apply(in: fx.context)

    #expect(try fx.count(FieldDefinition.self) == 1)
    #expect(try fx.count(Entry.self) == 3, "the entries stay")
    #expect(try fx.count(FieldValue.self) == 3, "only the deleted field's values are gone")
    #expect((project.entries ?? []).allSatisfy { ($0.values ?? []).map(\.field?.id) == [keep.id] })
}

@Test @MainActor func fieldWithoutDataCanChangeTypeAndBeDeleted() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let keep = try fx.service.addField(to: project, name: "keep", type: .text)
    let drop = try fx.service.addField(to: project, name: "drop", type: .count)
    var draft = fx.draft(of: project)
    var first = try #require(draft.fields.first { $0.id == keep.id })
    #expect(first.canChangeType)
    do { let result = first.setType(.number); #expect(result) }
    draft.update(first)
    do { let result = draft.removeField(id: drop.id); #expect(result) }

    _ = try draft.apply(in: fx.context)
    #expect(keep.type == .number)
    #expect(try fx.count(FieldDefinition.self) == 1)
    #expect((project.fields ?? []).map(\.id) == [keep.id])
}

@Test @MainActor func fieldsReorderAndKeepNewOnesLast() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let a = try fx.service.addField(to: project, name: "a", type: .text)
    let b = try fx.service.addField(to: project, name: "b", type: .text)
    let c = try fx.service.addField(to: project, name: "c", type: .text)
    var draft = fx.draft(of: project)
    draft.moveFields(fromOffsets: IndexSet(integer: 2), toOffset: 0)   // c a b
    _ = draft.addField(name: "d", type: .text)
    #expect(draft.fields.map(\.name) == ["c", "a", "b", "d"])

    _ = try draft.apply(in: fx.context)
    #expect(fx.service.activeFields(of: project).map(\.name) == ["c", "a", "b", "d"])
    _ = (a, b, c)
}

@Test @MainActor func moveFieldsFollowsListMoveSemantics() throws {
    var draft = ProjectDraft(suggestedColorIndex: 0)
    for name in ["a", "b", "c", "d"] { _ = draft.addField(name: name, type: .text) }
    draft.moveFields(fromOffsets: IndexSet(integer: 0), toOffset: 3)   // b c a d
    #expect(draft.fields.map(\.name) == ["b", "c", "a", "d"])
    draft.moveFields(fromOffsets: IndexSet([1, 3]), toOffset: 0)       // c d b a
    #expect(draft.fields.map(\.name) == ["c", "d", "b", "a"])
}

@Test @MainActor func blankFieldNameIsRefusedAndBlocksSaving() throws {
    var draft = ProjectDraft(suggestedColorIndex: 0)
    draft.name = "A"
    do { let result = draft.addField(name: "  ", type: .text); #expect(result == nil) }
    let added_field = draft.addField(name: "x", type: .text)
    var field = try #require(added_field)
    #expect(draft.canSave)
    field.name = " "
    draft.update(field)
    #expect(!draft.canSave)
}

@Test @MainActor func disabledFieldsStayInTheDraftAndStayDisabled() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: project, name: "off", type: .text)
    f.isDisabled = true
    let draft = fx.draft(of: project)
    #expect(draft.fields.map(\.name) == ["off"])
    #expect(draft.fields[0].isDisabled)
    _ = try draft.apply(in: fx.context)
    #expect(f.isDisabled)
}

// MARK: - Options

@Test @MainActor func optionsAddRenameAndRemoveInTheDraft() throws {
    var field = DraftField(name: "x", type: .multiTag)
    do { let result = field.addOption(label: " Coffee "); #expect(result) }
    do { let result = field.addOption(label: "coffee"); #expect(!result) }      // duplicate
    do { let result = field.addOption(label: "  "); #expect(!result) }           // blank
    do { let result = field.addOption(label: "Tea"); #expect(result) }
    #expect(field.liveOptions.map(\.label) == ["Coffee", "Tea"])

    let tea = field.liveOptions[1].id
    do { let result = field.renameOption(id: tea, to: " Green tea "); #expect(result) }
    do { let result = field.renameOption(id: tea, to: "COFFEE"); #expect(!result) }   // collides with another option
    do { let result = field.renameOption(id: tea, to: " "); #expect(!result) }
    #expect(field.liveOptions.map(\.label) == ["Coffee", "Green tea"])

    field.removeOption(id: tea)
    #expect(field.liveOptions.map(\.label) == ["Coffee"])
}

@Test @MainActor func appliedOptionChangesGoThroughTheService() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let tags = try fx.service.addField(to: project, name: "tags", type: .multiTag)
    let used = try fx.service.addOption(to: tags, label: "used")
    let unused = try fx.service.addOption(to: tags, label: "unused")
    let renamed = try fx.service.addOption(to: tags, label: "old")
    let entry = try fx.entries.logNow(project)
    try fx.entries.setValue(.options([used.id]), for: tags, in: entry)

    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    field.removeOption(id: used.id)
    field.removeOption(id: unused.id)
    do { let result = field.renameOption(id: renamed.id, to: "new"); #expect(result) }
    field.addOption(label: "fresh")
    draft.update(field)
    _ = try draft.apply(in: fx.context)

    // Referenced option is soft-removed, unreferenced one is gone, the rename keeps the id.
    #expect(tags.options.first { $0.id == used.id }?.isRemoved == true)
    #expect(!tags.options.contains { $0.id == unused.id })
    #expect(tags.options.first { $0.id == renamed.id }?.label == "new")
    #expect(fx.service.activeOptions(of: tags).map(\.label) == ["new", "fresh"])
}

@Test @MainActor func addingARemovedLabelRestoresItInTheDraft() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let tags = try fx.service.addField(to: project, name: "tags", type: .multiTag)
    let used = try fx.service.addOption(to: tags, label: "Coffee")
    try fx.entries.setValue(.options([used.id]), for: tags, in: try fx.entries.logNow(project))
    try fx.service.removeOption(used.id, from: tags)

    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.liveOptions.isEmpty)
    do { let result = field.addOption(label: "coffee"); #expect(result) }
    #expect(field.liveOptions.map(\.id) == [used.id])
    draft.update(field)
    _ = try draft.apply(in: fx.context)
    #expect(tags.options.count == 1)
    #expect(tags.options[0].isRemoved == false)
}

@Test @MainActor func scaleWithoutDataCanReorderLevels() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let scale = try fx.service.addField(to: project, name: "s", type: .scale)
    let low = try fx.service.addOption(to: scale, label: "low")
    let mid = try fx.service.addOption(to: scale, label: "mid")
    let high = try fx.service.addOption(to: scale, label: "high")

    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.canReorderOptions)
    field.moveOptions(fromOffsets: IndexSet(integer: 2), toOffset: 0)
    draft.update(field)
    _ = try draft.apply(in: fx.context)
    #expect(scale.options.map(\.id) == [high.id, low.id, mid.id])
}

@Test(arguments: [FieldType.singleChoice, .multiTag]) @MainActor
func choiceOptionsReorderEvenWithDataAndEntriesKeepTheirChoice(type: FieldType) throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "Coffee")
    let field = try fx.service.addField(to: project, name: "Size", type: type)
    let small = try fx.service.addOption(to: field, label: "small")
    let gone = try fx.service.addOption(to: field, label: "gone")
    let large = try fx.service.addOption(to: field, label: "large")
    let entry = try fx.entries.logNow(project)
    let chosen = type == .multiTag ? [small.id, gone.id] : [gone.id]   // single choice holds one
    try fx.entries.setValue(.options(chosen), for: field, in: entry)
    try fx.service.removeOption(gone.id, from: field)   // used, so soft-removed

    var draft = fx.draft(of: project)
    var row = try #require(draft.fields.first)
    #expect(row.canReorderOptions)
    row.moveOptions(fromOffsets: IndexSet(integer: 1), toOffset: 0)   // large above small
    draft.update(row)
    _ = try draft.apply(in: fx.context)

    #expect(fx.service.activeOptions(of: field).map(\.id) == [large.id, small.id])
    #expect(field.options.contains { $0.id == gone.id && $0.isRemoved }, "the removed option is kept")
    #expect(field.values?.first?.optionIDs == chosen, "the entry is unchanged")
}

@Test @MainActor func scaleWithDataReordersLevelsAndEntriesKeepTheirLevel() throws {
    let fx = try Fixture()
    let (project, scale, options) = try fx.projectWithScaleData()   // low, mid (used), high
    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.canReorderOptions)
    field.moveOptions(fromOffsets: IndexSet(integer: 2), toOffset: 0)   // high, low, mid
    do { let result = field.renameOption(id: options[1].id, to: "medium"); #expect(result) }
    field.removeOption(id: options[0].id)
    field.addOption(label: "extreme")
    draft.update(field)
    _ = try draft.apply(in: fx.context)

    #expect(scale.options.prefix(3).map(\.id) == [options[2].id, options[0].id, options[1].id])
    #expect(scale.options.map(\.isRemoved) == [false, true, false, false], "removed levels stay, soft")
    #expect(scale.options[2].label == "medium")
    #expect(scale.options[3].label == "extreme")
    #expect(scale.values?.first?.optionIDs == [options[1].id], "the entry keeps its level")
}

// MARK: - Service additions

@Test @MainActor func serviceRenamesOptionsKeepingIdentity() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let field = try fx.service.addField(to: project, name: "f", type: .singleChoice)
    let option = try fx.service.addOption(to: field, label: "a")
    try fx.service.renameOption(option.id, in: field, to: "  b ")
    #expect(field.options.map(\.label) == ["b"])
    #expect(field.options[0].id == option.id)
    #expect(throws: ProjectServiceError.emptyName) { try fx.service.renameOption(option.id, in: field, to: " ") }
}

@Test @MainActor func serviceReordersScaleLevelsWithData() throws {
    let fx = try Fixture()
    let (_, scale, options) = try fx.projectWithScaleData()
    try fx.service.reorderOptions(of: scale, to: options.reversed().map(\.id))
    #expect(scale.options.map(\.id) == options.reversed().map(\.id))
    #expect(scale.values?.first?.optionIDs == [options[1].id])
}

@Test @MainActor func serviceSoftRemovesAnyScaleLevelOnceThereIsData() throws {
    let fx = try Fixture()
    let (_, scale, options) = try fx.projectWithScaleData()
    try fx.service.removeOption(options[0].id, from: scale)   // unreferenced, but it holds a level position
    #expect(scale.options.map(\.id) == options.map(\.id))
    #expect(scale.options[0].isRemoved)
}

// MARK: - All-or-nothing apply, no-op apply, dirtiness

private struct Snapshot: Equatable {
    var projects: [String]
    var fields: [String]
    var options: [String]

    @MainActor init(_ context: ModelContext) throws {
        let projects = try context.fetch(FetchDescriptor<Project>())
        self.projects = projects.map { "\($0.id)|\($0.name)|\($0.colorIndex)" }.sorted()
        let fields = try context.fetch(FetchDescriptor<FieldDefinition>())
        self.fields = fields.map {
            "\($0.id)|\($0.name)|\($0.type)|\($0.sortIndex)|\($0.isRequired)|\($0.isDisabled)|\($0.unit ?? "nil")|\($0.decimals)|\($0.ratingMax)|\($0.project?.id.uuidString ?? "-")"
        }.sorted()
        self.options = fields.flatMap { f in f.options.map { "\(f.id)|\($0.id)|\($0.label)|\($0.isRemoved)" } }
    }
}

private struct Injected: Error {}

@Test @MainActor func unchangedDraftWritesNothingAndNormalisesNothing() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let number = try fx.service.addField(to: project, name: "n", type: .number)
    number.unit = ""
    number.decimals = 7
    let rating = try fx.service.addField(to: project, name: "r", type: .rating)
    rating.ratingMax = 8
    let choice = try fx.service.addField(to: project, name: "c", type: .singleChoice)
    try fx.service.addOption(to: choice, label: "x")
    let text = try fx.service.addField(to: project, name: "t", type: .text)
    text.unit = "ignored"
    text.decimals = 9
    try fx.context.save()
    let before = try Snapshot(fx.context)

    let draft = fx.draft(of: project)
    #expect(!draft.isDirty)
    _ = try draft.stage(in: fx.context)
    #expect(!fx.context.hasChanges)
    try draft.apply(in: fx.context)
    #expect(try Snapshot(fx.context) == before)
    #expect(number.unit == "")
    #expect(number.decimals == 7)
    #expect(rating.ratingMax == 8)
}

@Test @MainActor func staleDataMakesApplyFailWithoutTouchingTheStore() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let a = try fx.service.addField(to: project, name: "a", type: .text)
    try fx.service.addField(to: project, name: "b", type: .text)
    var draft = fx.draft(of: project)
    let before = try Snapshot(fx.context)

    // The field gets data after the editor opened (widget, Siri), then the draft makes legal-looking edits.
    try fx.entries.setValue(.text("hello"), for: a, in: try fx.entries.logNow(project))
    let withData = try Snapshot(fx.context)
    draft.name = "Renamed"
    var edited = try #require(draft.fields.first { $0.id == a.id })
    edited.name = "a2"
    let changedType = edited.setType(.number)
    #expect(changedType)
    draft.update(edited)
    let added = draft.addField(name: "new", type: .singleChoice)
    var newField = try #require(added)
    newField.addOption(label: "opt")
    draft.update(newField)

    #expect(throws: ProjectServiceError.typeLockedByData) { try draft.apply(in: fx.context) }
    #expect(try Snapshot(fx.context) == withData)
    _ = before

    // Retry without the illegal edit: exactly one copy of everything new.
    var fixed = try #require(draft.fields.first { $0.id == a.id })
    #expect(fixed.type == .number)
    // The draft cannot set the type back (it believes there is no data), so rebuild only that edit.
    fixed = DraftField(a, hasData: true)
    draft.update(fixed)
    try draft.apply(in: fx.context)
    #expect(project.name == "Renamed")
    #expect(try fx.count(FieldDefinition.self) == 3)
    let created = (project.fields ?? []).filter { $0.name == "new" }
    #expect(created.count == 1)
    #expect(created[0].options.map(\.label) == ["opt"])
    #expect(a.type == .text)
}

@Test @MainActor func failureAfterWritingRollsBackEverythingAndRetryDoesNotDuplicate() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "A")
    let tags = try fx.service.addField(to: project, name: "tags", type: .multiTag)
    try fx.service.addOption(to: tags, label: "keep")
    let before = try Snapshot(fx.context)

    var draft = fx.draft(of: project)
    draft.name = "Renamed"
    draft.colorIndex = 5
    var field = try #require(draft.fields.first)
    field.addOption(label: "added")
    draft.update(field)
    let added = draft.addField(name: "new", type: .count)
    #expect(added != nil)

    #expect(throws: Injected.self) { try draft.apply(in: fx.context, beforeSave: { throw Injected() }) }
    #expect(try Snapshot(fx.context) == before)
    // Undone, not rolled back: whatever is still pending changes nothing when saved.
    try fx.context.save()
    #expect(try Snapshot(ModelContext(fx.context.container)) == before)

    try draft.apply(in: fx.context)
    #expect(try fx.count(FieldDefinition.self) == 2)
    #expect(tags.options.map(\.label) == ["keep", "added"])
    #expect(project.name == "Renamed")
}

@Test @MainActor func failedApplyOfANewProjectLeavesNothing() throws {
    let fx = try Fixture()
    var draft = try fx.newDraft()
    draft.name = "New"
    let addedField = draft.addField(name: "f", type: .singleChoice)
    var field = try #require(addedField)
    field.addOption(label: "o")
    draft.update(field)
    #expect(throws: Injected.self) { try draft.apply(in: fx.context, beforeSave: { throw Injected() }) }
    #expect(try fx.count(Project.self) == 0)
    #expect(try fx.count(FieldDefinition.self) == 0)
    try fx.context.save()   // nothing left pending that a later save would write
    #expect(try ModelContext(fx.context.container).fetchCount(FetchDescriptor<Project>()) == 0)
    #expect(try ModelContext(fx.context.container).fetchCount(FetchDescriptor<FieldDefinition>()) == 0)
    // Retrying gives one project with one field.
    try draft.apply(in: fx.context)
    #expect(try fx.count(Project.self) == 1)
    #expect(try fx.count(FieldDefinition.self) == 1)
}

@Test @MainActor func draftKnowsWhenItDiffersFromItsStart() throws {
    let fx = try Fixture()
    var fresh = try fx.newDraft()
    #expect(!fresh.isDirty)
    fresh.name = "x"
    #expect(fresh.isDirty)
    fresh.name = ""
    #expect(!fresh.isDirty)
    let added = fresh.addField(name: "f", type: .text)
    #expect(fresh.isDirty)
    fresh.removeField(id: try #require(added).id)
    #expect(!fresh.isDirty)

    let project = try fx.service.createProject(name: "A")
    let f = try fx.service.addField(to: project, name: "f", type: .text)
    var existing = fx.draft(of: project)
    #expect(!existing.isDirty)
    existing.colorIndex += 1
    #expect(existing.isDirty)
    existing.colorIndex -= 1
    #expect(!existing.isDirty)
    existing.removeField(id: f.id)
    #expect(existing.isDirty)
}

// MARK: - Rating maximum (locked by data, like the type)

@Test @MainActor func ratingMaximumIsLockedOnceTheFieldHasData() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "Pain")
    let rating = try fx.service.addField(to: project, name: "Level", type: .rating)
    let entry = try fx.entries.logNow(project)
    try fx.entries.setValue(.number(4), for: rating, in: entry)

    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.canChangeRatingMax == false)
    let changed = field.setRatingMax(10)
    #expect(changed == false)
    #expect(field.ratingMax == 5)
    draft.update(field)
    try draft.apply(in: fx.context)
    #expect(rating.ratingMax == 5)

    #expect(throws: ProjectServiceError.ratingMaxLockedByData) {
        try fx.service.changeRatingMax(of: rating, to: 10)
    }
    #expect(rating.ratingMax == 5)
}

@Test @MainActor func ratingMaximumChangesFreelyWithoutData() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "Pain")
    let rating = try fx.service.addField(to: project, name: "Level", type: .rating)

    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    #expect(field.canChangeRatingMax)
    let changed = field.setRatingMax(10)
    #expect(changed)
    draft.update(field)
    try draft.apply(in: fx.context)
    #expect(rating.ratingMax == 10)

    try fx.service.changeRatingMax(of: rating, to: 5)
    #expect(rating.ratingMax == 5)
}

@Test @MainActor func staleRatingMaximumChangeFailsWithoutTouchingTheStore() throws {
    let fx = try Fixture()
    let project = try fx.service.createProject(name: "Pain")
    let rating = try fx.service.addField(to: project, name: "Level", type: .rating)
    var draft = fx.draft(of: project)
    var field = try #require(draft.fields.first)
    let changed = field.setRatingMax(10)
    #expect(changed)
    draft.name = "Pain level"
    draft.update(field)

    // Data arrives after the editor opened (Siri, the widget).
    let entry = try fx.entries.logNow(project)
    try fx.entries.setValue(.number(4), for: rating, in: entry)

    #expect(throws: ProjectServiceError.ratingMaxLockedByData) { try draft.apply(in: fx.context) }
    #expect(rating.ratingMax == 5)
    #expect(project.name == "Pain")
}
