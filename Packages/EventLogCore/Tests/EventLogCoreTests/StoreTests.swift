import Foundation
import Testing
import SwiftData
@testable import EventLogCore

@Test func inMemoryContainerOpens() throws {
    let container = try Store.container(inMemory: true)
    #expect(container.configurations.first?.isStoredInMemoryOnly == true)
}

@Test func appGroupIDKeepsTheOriginalGroupSoDataSurvivesTheRename() {
    #expect(Store.appGroupID == "group.dev.sinceapp.app")
}

@Test func storeLivesInGroupContainerWhenAvailable() throws {
    let group = FileManager.default.temporaryDirectory.appending(path: "group-\(UUID().uuidString)")
    #expect(try Store.storeURL(groupContainer: group) == group.appending(path: "EventLog.store"))
    #expect(try Store.storeURL(groupContainer: group, fallbackAllowed: false) == group.appending(path: "EventLog.store"))
}

/// On a device a missing App Group container must not silently open a second, private store.
@Test func missingGroupContainerIsAnErrorUnlessFallbackIsAllowed() throws {
    #expect(throws: StoreError.appGroupUnavailable) {
        try Store.storeURL(groupContainer: nil, fallbackAllowed: false)
    }
    let fallback = try Store.storeURL(groupContainer: nil, fallbackAllowed: true)
    #expect(fallback.lastPathComponent == "EventLog.store")
    #expect(fallback.deletingLastPathComponent().lastPathComponent == "Application Support")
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
