import Foundation
import SwiftData
import Testing
@testable import EventLogCore

// U2: the details sheet starts at a medium height for a short form.
@Test func detailsSheetStartsAtMediumForFourFieldsOrFewer() {
    #expect(EntrySheetSizing.startsAtMedium(activeFieldCount: 0))
    #expect(EntrySheetSizing.startsAtMedium(activeFieldCount: 4))
    #expect(EntrySheetSizing.startsAtMedium(activeFieldCount: 5) == false)
}

// U4: the required-fields sheet puts the keyboard up when its first field is typed into.
@Test func onlyNumberAndTextFieldsTakeTheKeyboard() {
    #expect(FieldType.number.takesKeyboardInput)
    #expect(FieldType.text.takesKeyboardInput)
    for type in FieldType.allCases where type != .number && type != .text {
        #expect(type.takesKeyboardInput == false, "\(type)")
    }
}

@Test @MainActor func firstRequiredFieldIsFocusedOnlyWhenItTakesTheKeyboard() throws {
    let context = ModelContext(try Store.container(inMemory: true))
    let projects = ProjectService(context: context)
    let project = try projects.createProject(name: "Fever")
    let level = try projects.addField(to: project, name: "Level", type: .scale)
    let temperature = try projects.addField(to: project, name: "Temperature", type: .number)
    let entries = EntryService(context: context)

    temperature.isRequired = true
    #expect(entries.autofocusField(of: project)?.id == temperature.id)

    level.isRequired = true   // a level comes first now: no keyboard
    #expect(entries.autofocusField(of: project) == nil)
}

// Widget → app: "since://log?project=<uuid>".
@Test func logLinkRoundTrips() throws {
    let id = UUID()
    let url = LogLink.url(projectID: id)
    #expect(url.scheme == "since")
    #expect(url.host() == "log")
    #expect(LogLink.projectID(from: url) == id)
}

@Test func logLinkRejectsOtherURLs() {
    let id = UUID().uuidString
    #expect(LogLink.projectID(from: URL(string: "since://log?project=not-a-uuid")!) == nil)
    #expect(LogLink.projectID(from: URL(string: "since://log")!) == nil)
    #expect(LogLink.projectID(from: URL(string: "since://open?project=\(id)")!) == nil)
    #expect(LogLink.projectID(from: URL(string: "https://log?project=\(id)")!) == nil)
    #expect(LogLink.projectID(from: URL(string: "SINCE://log?project=\(id)")!) != nil)
}

// The widget's link opens the required-fields sheet only for an active project that still has
// required fields; anything else changes nothing in the app.
@Test @MainActor func logLinkTargetsOnlyAnActiveProjectThatStillNeedsDetails() throws {
    let context = ModelContext(try Store.container(inMemory: true))
    let projects = ProjectService(context: context)
    let entries = EntryService(context: context)
    let pain = try projects.createProject(name: "Pain")
    let level = try projects.addField(to: pain, name: "Level", type: .rating)
    level.isRequired = true
    let cola = try projects.createProject(name: "Cola")
    try context.save()

    #expect(try entries.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)) === pain)
    #expect(try entries.requiredFieldsTarget(for: LogLink.url(projectID: cola.id)) == nil, "no longer needs details")
    #expect(try entries.requiredFieldsTarget(for: LogLink.url(projectID: UUID())) == nil, "gone")
    #expect(try entries.requiredFieldsTarget(for: URL(string: "https://example.com")!) == nil)

    level.isDisabled = true
    #expect(try entries.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)) == nil, "required field hidden")
    level.isDisabled = false
    try projects.setArchived(pain, true)
    #expect(try entries.requiredFieldsTarget(for: LogLink.url(projectID: pain.id)) == nil, "archived")
    #expect(try context.fetchCount(FetchDescriptor<Entry>()) == 0)
}
