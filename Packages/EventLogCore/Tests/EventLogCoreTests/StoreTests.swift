import Testing
import SwiftData
@testable import EventLogCore

@Test func inMemoryContainerOpens() throws {
    let container = try Store.container(inMemory: true)
    #expect(container.configurations.first?.isStoredInMemoryOnly == true)
}
