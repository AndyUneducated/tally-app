import EventLogCore
import Foundation
import SwiftData
import SwiftUI

/// Export and import for Settings and the detail page: builds the archive into a file for the share
/// sheet, reads a picked file, and runs imports through `ImportService` (one save each). After an
/// import the home grid, Siri's project names and the widget are refreshed.
@MainActor
struct DataTransfer {
    let model: HomeModel

    /// A file ready for the share sheet.
    struct ExportFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    /// Writes `Tally-export-<date>.zip` (or `Tally-<project>-<date>.zip`) into a fresh temporary
    /// folder, so the name the share sheet shows (and AirDrop keeps) is exactly that.
    func export(_ project: Project? = nil, now: Date = .now) throws -> ExportFile {
        let service = ExportService(context: model.context)
        let archive = try service.archive(of: project.map(ExportScope.project) ?? .all, now: now, appVersion: Self.appVersion)
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "Export", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())   // earlier exports
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: archive.fileName)
        try archive.data.write(to: url, options: .atomic)
        return ExportFile(url: url)
    }

    /// Reads a file the importer picked (outside the sandbox, hence the security scope), off the
    /// main actor: a big file must not freeze the screen. Files over the import limit are refused
    /// before they are read.
    static func read(_ url: URL) async throws -> ImportSource {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= ImportSource.sizeLimit else { throw ImportError.tooLarge }
            let data: Data
            do { data = try Data(contentsOf: url, options: .mappedIfSafe) } catch { throw ImportError.unreadable }
            return try ImportSource.read(data)
        }.value
    }

    /// Removes an exported file once its share sheet has closed.
    static func discard(_ file: ExportFile) {
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
    }

    func summarize(_ document: ExportDocument) throws -> SinceImportSummary {
        try ImportService(context: model.context).summarize(document)
    }

    func importArchive(_ document: ExportDocument) throws -> SinceImportSummary {
        defer { model.projectListChanged() }
        return try ImportService(context: model.context).importArchive(document)
    }

    func previewCSV(_ table: CSVTable, plan: CSVImportPlan) throws -> CSVImportResult {
        try ImportService(context: model.context).previewCSV(table, plan: plan)
    }

    func importCSV(_ table: CSVTable, plan: CSVImportPlan) throws -> CSVImportResult {
        defer { model.projectListChanged() }
        return try ImportService(context: model.context).importCSV(table, plan: plan)
    }

    /// Every project, active first, for the CSV import's project picker.
    func allProjects() -> [Project] {
        let all = (try? model.context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return all.filter { !$0.isArchived } + all.filter(\.isArchived)
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The message for an import or export that failed.
    static func message(for error: any Error) -> LocalizedStringResource {
        switch error as? ImportError {
        case .unsupportedVersion(let version):
            "This file was exported by a newer version of Tally (format \(version)). Update the app to import it."
        case .notASinceExport:
            "This JSON file isn't a Tally export."
        case .noDataFile:
            "This .zip file has no data.json, so it isn't a Tally export."
        case .unreadable:
            "The file can't be read. It may be damaged."
        case .invalidData:
            "The file's data is damaged, so nothing was imported."
        case .emptyCSV:
            "The CSV file needs a header row and at least one row of data."
        case .projectNotFound:
            "The project no longer exists."
        case .emptyProjectName:
            "Enter a name for the new project."
        case .tooLarge:
            "The file is too large to import (over 256 MB)."
        case .fieldMappedTwice:
            "Two columns go to the same detail. Choose a different detail for one of them."
        case nil:
            "The import wasn't saved, and nothing changed. Try again."
        }
    }
}

/// The system share sheet for one file.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
