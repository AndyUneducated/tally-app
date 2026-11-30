import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Format 1.1 adds the per-project advanced options; 1.0 files (without them) still import, with
/// the options off.
@MainActor
struct ExportAdvancedTests {
    private func dataJSON(_ document: ExportDocument) throws -> [String: Any] {
        let file = try #require(ExportPackage.files(for: document).first { $0.path == "data.json" })
        return try #require(try JSONSerialization.jsonObject(with: file.data) as? [String: Any])
    }

    @Test func dataJSONCarriesTheAdvancedOptions() throws {
        let fixture = try ExportFixture()
        let document = try ExportService(context: fixture.context).document(of: .all)
        #expect(document.formatVersion == "1.1")
        let projects = try #require(try dataJSON(document)["projects"] as? [[String: Any]])
        #expect(projects[0]["predictsNext"] as? Bool == true)
        #expect(projects[0]["remindsWhenOverdue"] as? Bool == true)
        #expect(projects[1]["predictsNext"] as? Bool == false)
        #expect(projects[1]["remindsWhenOverdue"] as? Bool == false)
    }

    @Test func schemaAndReadmeDescribeThem() throws {
        let fixture = try ExportFixture()
        let files = ExportPackage.files(for: try ExportService(context: fixture.context).document(of: .all))
        let schema = String(decoding: try #require(files.first { $0.path == "schema.json" }).data, as: UTF8.self)
        #expect(schema.contains("\"predictsNext\""))
        #expect(schema.contains("\"remindsWhenOverdue\""))
        let parsed = try JSONSerialization.jsonObject(with: Data(schema.utf8)) as? [String: Any]
        #expect(parsed != nil)
        let readme = String(decoding: try #require(files.first { $0.path == "README.md" }).data, as: UTF8.self)
        #expect(readme.contains("Predicts the next time"))
        #expect(readme.contains("predictsNext"))
    }

    @Test func roundTripKeepsTheOptions() throws {
        let fixture = try ExportFixture()
        let archive = try ExportPackage.archive(for: try ExportService(context: fixture.context).document(of: .all))
        guard case .since(let read) = try ImportSource.read(archive) else {
            Issue.record("not a Since export")
            return
        }
        let container = try Store.container(inMemory: true)
        try ImportService(context: ModelContext(container)).importArchive(read)
        #expect(try StoreSnapshot(container, millisecondDates: true) == StoreSnapshot(fixture.container, millisecondDates: true))
        let imported = try ModelContext(container).fetch(FetchDescriptor<Project>()).first { $0.id == fixture.headache.id }
        #expect(imported?.predictsNext == true)
        #expect(imported?.remindsWhenOverdue == true)
    }

    @Test func aVersionOneZeroFileWithoutTheOptionsImportsWithThemOff() throws {
        let fixture = try ExportFixture()
        var root = try dataJSON(try ExportService(context: fixture.context).document(of: .all))
        root["formatVersion"] = "1.0"
        var projects = try #require(root["projects"] as? [[String: Any]])
        for index in projects.indices {
            projects[index].removeValue(forKey: "predictsNext")
            projects[index].removeValue(forKey: "remindsWhenOverdue")
        }
        root["projects"] = projects
        let old = try JSONSerialization.data(withJSONObject: root)
        #expect(!String(decoding: old, as: UTF8.self).contains("predictsNext"))

        guard case .since(let read) = try ImportSource.read(old) else {
            Issue.record("not a Since export")
            return
        }
        #expect(read.projects.allSatisfy { !$0.predictsNext && !$0.remindsWhenOverdue })
        let container = try Store.container(inMemory: true)
        let summary = try ImportService(context: ModelContext(container)).importArchive(read)
        #expect(summary.newProjects == 2)
        #expect(summary.newEntries == 3)
        let imported = try ModelContext(container).fetch(FetchDescriptor<Project>())
        #expect(imported.count == 2)
        #expect(imported.allSatisfy { !$0.predictsNext && !$0.remindsWhenOverdue })
        #expect(imported.first { $0.id == fixture.headache.id }?.tracksTime == true)
    }
}
