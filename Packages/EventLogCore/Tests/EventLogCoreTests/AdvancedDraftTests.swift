import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// The per-project advanced options go through `ProjectDraft` like everything else: written on
/// apply only, only when they differ, and undone with the rest when the save fails.
@MainActor
struct AdvancedDraftTests {
    struct Refused: Error {}

    private func store() throws -> (ModelContext, ProjectService) {
        let context = ModelContext(try Store.container(inMemory: true))
        return (context, ProjectService(context: context))
    }

    @Test func newProjectsStartWithEveryAdvancedOptionOff() throws {
        let (context, service) = try store()
        let draft = ProjectDraft(suggestedColorIndex: 0)
        #expect(!draft.tracksTime && !draft.predictsNext && !draft.remindsWhenOverdue)
        var named = draft
        named.name = "A"
        let project = try named.apply(in: context)
        #expect(!project.tracksTime && !project.predictsNext && !project.remindsWhenOverdue)
        _ = service
    }

    @Test func optionsAreWrittenOnlyOnApply() throws {
        let (context, service) = try store()
        let project = try service.createProject(name: "Haircut")
        var draft = ProjectDraft(project: project, service: service)
        #expect(!draft.isDirty)
        draft.tracksTime = true
        draft.predictsNext = true
        draft.remindsWhenOverdue = true
        #expect(draft.isDirty)
        #expect(!project.tracksTime && !project.predictsNext && !project.remindsWhenOverdue)
        try draft.apply(in: context)
        #expect(project.tracksTime && project.predictsNext && project.remindsWhenOverdue)

        let reopened = ProjectDraft(project: project, service: service)
        #expect(reopened.tracksTime && reopened.predictsNext && reopened.remindsWhenOverdue)
        #expect(!reopened.isDirty)
    }

    @Test func anUntouchedDraftLeavesStoredOptionsAlone() throws {
        // The editor with the global switches off never shows these; saving it must keep them.
        let (context, service) = try store()
        let project = try service.createProject(name: "Haircut")
        project.tracksTime = true
        project.predictsNext = true
        try context.save()
        var draft = ProjectDraft(project: project, service: service)
        draft.name = "Hair"
        _ = try draft.stage(in: context)
        try draft.apply(in: context)
        #expect(project.tracksTime && project.predictsNext && !project.remindsWhenOverdue)
    }

    @Test func aRefusedSaveUndoesTheOptions() throws {
        let (context, service) = try store()
        let project = try service.createProject(name: "Haircut")
        var draft = ProjectDraft(project: project, service: service)
        draft.tracksTime = true
        draft.predictsNext = true
        draft.remindsWhenOverdue = true
        #expect(throws: Refused.self) { try draft.apply(in: context, beforeSave: { throw Refused() }) }
        #expect(!project.tracksTime && !project.predictsNext && !project.remindsWhenOverdue)
        try draft.apply(in: context)
        #expect(project.tracksTime && project.predictsNext && project.remindsWhenOverdue)
    }
}
