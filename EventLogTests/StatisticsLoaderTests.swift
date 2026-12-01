import Foundation
import SwiftData
import Testing
@testable import EventLog
import EventLogCore

/// The statistics page's model loads for the demo seed: the six-month demo project gives every
/// section something to show, and a never-logged demo project loads as empty.
@MainActor
struct StatisticsLoaderTests {
    private func seeded() throws -> (ModelContainer, [Project]) {
        let container = try Store.container(inMemory: true)
        try DemoSeed.run(in: container.mainContext)
        try DemoSeed.runStatistics(in: container.mainContext)
        let projects = try ProjectService(context: container.mainContext).activeProjects()
        return (container, projects)
    }

    @Test func loadsTheDemoStatisticsProject() async throws {
        let (container, projects) = try seeded()
        let names = [DemoSeed.statsProjectName.en, DemoSeed.statsProjectName.zh]
        let project = try #require(projects.first { names.contains($0.name) })
        let loader = StatisticsLoader()
        #expect(loader.statistics == nil)
        await loader.load(project, today: .today(), showsTime: true)
        let s = try #require(loader.statistics)
        #expect(s.totalEntries == project.entries?.count)
        #expect(s.totalEntries > 50)
        #expect(s.intervals.hasEnoughData)
        // The months before this one (on the 1st the current month can still be empty).
        #expect(s.monthly.dropLast().suffix(5).allSatisfy { $0.count > 0 })
        #expect(s.hours != nil)
        #expect(s.fields.count == 10)
        #expect(s.fields.last?.field.isDisabled == true, "the disabled detail comes last")
        #expect(s.fields.allSatisfy { $0.total == s.totalEntries })
        #expect(s.fields.contains { $0.field.type == .singleChoice && $0.options.contains(where: \.isRemoved) })
        #expect(!s.comparisons.isEmpty)
        _ = container
    }

    @Test func loadsANeverLoggedProjectAsEmpty() async throws {
        let (container, projects) = try seeded()
        let project = try #require(projects.first { $0.name == "Headache" || $0.name == "头疼" })
        let loader = StatisticsLoader()
        await loader.load(project, today: .today(), showsTime: true)
        let s = try #require(loader.statistics)
        #expect(s.totalEntries == 0)
        #expect(s.fields.count == 9)
        #expect(s.fields.allSatisfy { $0.filled == 0 })
        _ = container
    }
}
