import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Real stores written by earlier versions open with everything in them. The fixtures hold two
/// projects with every kind of detail and four entries each; they are never edited.
@MainActor
struct SchemaTests {
    @Test(arguments: ["store-0.4.0", "store-0.6.2"])
    func storesOfEarlierVersionsOpenComplete(_ name: String) throws {
        let fixture = try #require(Bundle.module.url(forResource: name, withExtension: "sqlite", subdirectory: "Fixtures"))
        let folder = try TestFolder()
        let url = folder.url.appending(path: "EventLog.store")
        try FileManager.default.copyItem(at: fixture, to: url)
        for _ in 0..<2 {   // migrated, then opened again
            let container = try Store.container(at: url)
            let context = container.mainContext
            let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))
            #expect(projects.map(\.name) == ["P0", "P1"])
            for project in projects {
                #expect(project.tracksTime && !project.predictsNext && !project.remindsWhenOverdue)
                #expect(Set((project.fields ?? []).map(\.type)) == Set(FieldType.allCases))
                #expect((project.fields ?? []).allSatisfy { $0.options.map(\.isRemoved) == [false, true] && $0.unit == "ml" && $0.ratingMax == 10 })
                let entries = (project.entries ?? []).sorted { $0.dayKey < $1.dayKey }
                #expect(entries.map(\.dayKey) == [20261101, 20261102, 20261103, 20261104])
                #expect(entries.map { $0.occurredAt == nil } == [true, false, true, false])
                for entry in entries {
                    for field in project.fields ?? [] {
                        #expect(EntryService(context: context).input(for: field, in: entry) != nil, "\(field.name)")
                    }
                }
            }
            #expect(try EntryService(context: context).repairDayKeys() == 0)
        }
        let container = try Store.container(at: url)
        let project = try #require(try container.mainContext.fetch(FetchDescriptor<Project>()).first)
        try EntryService(context: container.mainContext).logNow(project)
        #expect(project.entries?.count == 5)
    }

    /// Fails when a model changes. Then: (1) only add attributes with a default value; (2) copy them
    /// in `StoreCopy`, the export and the import; (3) add a store of the last released version to
    /// Fixtures and to the test above; (4) update this list.
    @Test func modelsAreWhatThisVersionShips() {
        let shape = Schema(Store.models).entities.sorted { $0.name < $1.name }.map { entity in
            let attributes = entity.attributes.map { "\($0.name)\($0.isOptional ? "?" : "")" }.sorted()
            let relationships = entity.relationships.map { "\($0.name)>\($0.destination)" }.sorted()
            return "\(entity.name): " + (attributes + relationships).joined(separator: " ")
        }
        #expect(shape == [
            "Entry: createdAt dayKey id occurredAt? project>Project values>FieldValue",
            "FieldDefinition: decimals id isDisabled isRequired name options ratingMax sortIndex typeRaw unit? project>Project values>FieldValue",
            "FieldValue: bool? id number? optionIDs text? entry>Entry field>FieldDefinition",
            "Project: colorIndex createdAt id isArchived name predictsNext remindsWhenOverdue sortIndex tracksTime entries>Entry fields>FieldDefinition",
        ])
    }
}

/// A folder of its own. It outlives the test's variables, which may be released right after their last
/// use while SwiftData still reads the store; everything goes when the test process ends.
struct TestFolder {
    private static let root: URL = {
        atexit { try? FileManager.default.removeItem(at: TestFolder.root) }
        return FileManager.default.temporaryDirectory.appending(path: "TallyTests-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
    }()
    let url: URL
    init() throws {
        url = Self.root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
