import Foundation
import SwiftData
import Testing
import EventLogCore
@testable import EventLog

/// Settings' export and import as the app runs them.
@MainActor
struct DataTransferTests {
    private func makeModel(onChange: @escaping () -> Void = {}) throws -> (HomeModel, ModelContainer) {
        let container = try Store.container(inMemory: true)
        let model = HomeModel(context: container.mainContext, projectListDidChange: onChange, widgetsDidChange: {})
        return (model, container)
    }

    @Test func settingsExportWritesANamedArchiveWithEveryProject() async throws {
        let (model, container) = try makeModel()
        var draft = model.newDraft()
        draft.name = "Cola"
        #expect(model.save(draft))
        model.tap(try #require(model.projects.first))

        let file = try await DataTransfer(model: model).export()
        #expect(file.url.lastPathComponent == "Tally-export-\(ExportDates.day(LocalDay.today())).zip")
        #expect(FileManager.default.fileExists(atPath: file.url.path))
        let files = try ZipReader.files(in: Data(contentsOf: file.url))
        #expect(files.map(\.path) == ["README.md", "data.json", "schema.json", "csv/Cola.csv"])
        guard case .since(let document) = try ImportSource.read(Data(contentsOf: file.url)) else {
            Issue.record("the export does not read back")
            return
        }
        #expect(document.projects.map(\.name) == ["Cola"])
        #expect(document.projects.first?.entries.count == 1)
        #expect(document.appVersion?.isEmpty == false)
        _ = container
    }

    @Test func projectExportIsNamedAfterTheProject() async throws {
        let (model, container) = try makeModel()
        var draft = model.newDraft()
        draft.name = "Head/ache"
        #expect(model.save(draft))
        let file = try await DataTransfer(model: model).export(try #require(model.projects.first))
        #expect(file.url.lastPathComponent == "Tally-Head_ache-\(ExportDates.day(LocalDay.today())).zip")
        _ = container
    }

    @Test func importRefreshesTheGridAndSiriNames() async throws {
        let (source, sourceContainer) = try makeModel()
        var draft = source.newDraft()
        draft.name = "Cola"
        #expect(source.save(draft))
        let document = try ExportService(context: source.context).document(of: .all)

        var changes = 0
        let (model, container) = try makeModel { changes += 1 }
        let summary = try await DataTransfer(model: model).importArchive(document)
        #expect(summary.newProjects == 1)
        #expect(model.projects.map(\.name) == ["Cola"])
        #expect(changes == 1)
        _ = (sourceContainer, container)
    }

    @Test func aPickedFileIsReadOffTheMainActorAndTheExportIsRemovedAfterSharing() async throws {
        let (model, container) = try makeModel()
        var draft = model.newDraft()
        draft.name = "Cola"
        #expect(model.save(draft))
        let file = try await DataTransfer(model: model).export()
        guard case .since(let document) = try await DataTransfer.read(file.url) else {
            Issue.record("not read as a Since export")
            return
        }
        #expect(document.projects.map(\.name) == ["Cola"])

        let state = TransferState()
        state.sheet = .share(file)
        state.sheet = nil
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        _ = container
    }
}
