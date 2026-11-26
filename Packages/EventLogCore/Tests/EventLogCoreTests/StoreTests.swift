import Foundation
import Testing
import SwiftData
@testable import EventLogCore

@Test func inMemoryContainerOpens() throws {
    let container = try Store.container(inMemory: true)
    #expect(container.configurations.first?.isStoredInMemoryOnly == true)
}

@Test func appGroupIDMatchesTheBrandedPrefix() {
    #expect(Store.appGroupID == "group.dev.sinceapp.app")
}

@Test func storeLivesInGroupContainerWhenAvailable() throws {
    let group = FileManager.default.temporaryDirectory.appending(path: "group-\(UUID().uuidString)")
    #expect(try Store.storeURL(groupContainer: group) == group.appending(path: "EventLog.store"))
}

@Test @MainActor func twoContainersAtTheSameURLShareData() throws {
    // Models the app and the widget extension: separate containers on one store file.
    let directory = FileManager.default.temporaryDirectory.appending(path: "store-\(UUID().uuidString)")
    let url = try Store.storeURL(groupContainer: directory)
    defer { try? FileManager.default.removeItem(at: directory) }

    let app = try Store.container(at: url)
    try ProjectService(context: app.mainContext).createProject(name: "Shared")

    let widget = try Store.container(at: url)
    let seen = try ProjectService(context: widget.mainContext).activeProjects()
    #expect(seen.map(\.name) == ["Shared"])

    try EntryService(context: widget.mainContext).logNow(try #require(seen.first))
    #expect(try app.mainContext.fetch(FetchDescriptor<Entry>()).count == 1)
}
