import Foundation
import SwiftData
import Testing
@testable import EventLogCore

@MainActor
struct ExportTests {
    private let exportedAt = Date(timeIntervalSince1970: 1_796_040_000)   // 2026-11-30 20:00 +08:00

    private func export(_ fixture: ExportFixture, project: Project? = nil) throws -> (ExportDocument, [ZipFile]) {
        let document = try ExportService(context: fixture.context).document(
            of: project.map(ExportScope.project) ?? .all, exportedAt: exportedAt,
            timeZone: ExportFixture.shanghai, appVersion: "0.2.0 (3)")
        return (document, ExportPackage.files(for: document))
    }

    private func text(_ files: [ZipFile], _ path: String) throws -> String {
        let file = try #require(files.first { $0.path == path }, "no \(path) in \(files.map(\.path))")
        return String(decoding: file.data, as: UTF8.self)
    }

    private func json(_ files: [ZipFile]) throws -> [String: Any] {
        let file = try #require(files.first { $0.path == "data.json" })
        return try #require(try JSONSerialization.jsonObject(with: file.data) as? [String: Any])
    }

    @Test func packageHoldsTheFourKindsOfFile() throws {
        let fixture = try ExportFixture()
        let (_, files) = try export(fixture)
        #expect(files.map(\.path) == ["README.md", "data.json", "schema.json",
                                      "csv/头疼 Headache.csv", "csv/Old_one_ _x__.csv"])
        let schema = try #require(files.first { $0.path == "schema.json" })
        let parsed = try JSONSerialization.jsonObject(with: schema.data) as? [String: Any]
        #expect(parsed?["$schema"] as? String == "https://json-schema.org/draft/2020-12/schema")
    }

    @Test func dataJSONCarriesEverything() throws {
        let fixture = try ExportFixture()
        let root = try json(try export(fixture).1)
        #expect(root["format"] as? String == "since-export")
        #expect(root["formatVersion"] as? String == "1.1")
        #expect(root["exportedAt"] as? String == "2026-11-30T20:00:00.000+08:00")
        let projects = try #require(root["projects"] as? [[String: Any]])
        #expect(projects.count == 2)

        let headache = projects[0]
        #expect(headache["id"] as? String == fixture.headache.id.uuidString)
        #expect(headache["name"] as? String == "头疼 Headache")
        #expect(headache["tracksTime"] as? Bool == true)
        #expect(headache["symbolName"] == nil)
        let fields = try #require(headache["fields"] as? [[String: Any]])
        #expect(fields.compactMap { $0["type"] as? String }
                == ["scale", "multiTag", "boolean", "rating", "number", "count", "duration", "singleChoice", "text"])
        let tags = try #require(fields[1]["options"] as? [[String: Any]])
        #expect(tags.map { $0["label"] as? String } == ["熬夜", "Stress", "Wine, red"])
        #expect(tags.map { $0["isRemoved"] as? Bool } == [false, false, true])
        #expect(fields[6]["isDisabled"] as? Bool == true)
        #expect(fields[4]["unit"] as? String == "°C")
        #expect(fields[3]["ratingMax"] as? Int == 10)
        #expect(fields[0]["unit"] == nil, "unset optional attributes are absent")

        let entries = try #require(headache["entries"] as? [[String: Any]])
        #expect(entries.map { $0["date"] as? String } == ["2026-11-28", "2026-11-30"])
        #expect(entries[0]["time"] == nil, "a back-filled entry has no time")
        #expect((entries[0]["values"] as? [Any])?.isEmpty == true, "unset values are absent")
        #expect(entries[1]["time"] as? String == "2026-11-30T12:32:13.456+08:00")
        let values = try #require(entries[1]["values"] as? [[String: Any]])
        #expect(values.count == 9, "the disabled field's value is kept")
        let byField = Dictionary(uniqueKeysWithValues: values.map { ($0["fieldId"] as! String, $0) })
        let f = fixture.fields
        #expect(byField[f[.duration]!.id.uuidString]?["value"] as? Double == 90)
        #expect(byField[f[.boolean]!.id.uuidString]?["value"] as? Bool == false)
        #expect(byField[f[.number]!.id.uuidString]?["value"] as? Double == 38.5)
        #expect((byField[f[.multiTag]!.id.uuidString]?["value"] as? [String])?.count == 2)
        #expect(byField[f[.multiTag]!.id.uuidString]?["labels"] as? [String] == ["熬夜", "Wine, red"])
        #expect(byField[f[.scale]!.id.uuidString]?["labels"] as? [String] == ["中"])
        #expect(values.allSatisfy { $0["id"] is String })

        #expect(projects[1]["isArchived"] as? Bool == true)
    }

    @Test func csvHasOneRowPerEntryAndOneColumnPerField() throws {
        let fixture = try ExportFixture()
        let files = try export(fixture).1
        let csv = try #require(files.first { $0.path == "csv/头疼 Headache.csv" })
        #expect(Array(csv.data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let lines = String(decoding: csv.data.dropFirst(3), as: UTF8.self)
        #expect(lines == "date,time,程度,Triggers,Took medicine,Pain,Temperature,Pills,Lasted,Where,Notes\r\n"
            + "2026-11-28,,,,,,,,,,\r\n"
            + "2026-11-30,2026-11-30T12:32:13.456+08:00,中,\"熬夜; Wine, red\",false,7,38.5,2,90,Temple,"
            + "\"Woke up with it, \"\"bad\"\"\nsecond line\"\r\n")

        // A field named like a fixed column gets a distinct header; user text stays verbatim.
        let archived = try text(files, "csv/Old_one_ _x__.csv")
        #expect(archived == "\u{FEFF}date,time,date (2)\r\n2025-01-02,,\" spaced \"\r\n")
    }

    @Test func readmeExplainsFilesFieldsAndFormats() throws {
        let fixture = try ExportFixture()
        let readme = try text(try export(fixture).1, "README.md")
        for expected in ["data.json", "schema.json", "`csv/头疼 Headache.csv`", "## 头疼 Headache", "YYYY-MM-DD",
                         "ISO 8601", "1 = `轻` · 2 = `中` · 3 = `重`", "`Wine, red` (removed)", "disabled",
                         "°C", "out of 10", "minutes", "`true` / `false`", "archived", "`; `", "unset",
                         fixture.headache.id.uuidString, "Format version: 1.1"] {
            #expect(readme.contains(expected), "README lacks \(expected)")
        }
    }

    @Test func projectExportHoldsOnlyThatProject() throws {
        let fixture = try ExportFixture()
        let (document, files) = try export(fixture, project: fixture.archived)
        #expect(document.projects.map(\.id) == [fixture.archived.id])
        #expect(files.map(\.path) == ["README.md", "data.json", "schema.json", "csv/Old_one_ _x__.csv"])
        let day = LocalDay(year: 2026, month: 11, day: 30)
        #expect(ExportPackage.fileName(projectName: nil, on: day) == "Since-export-2026-11-30.zip")
        #expect(ExportPackage.fileName(projectName: "头疼 Headache", on: day) == "Since-头疼 Headache-2026-11-30.zip")
        #expect(ExportPackage.fileName(projectName: "a/b", on: day) == "Since-a_b-2026-11-30.zip")
    }

    @Test func fileNamesAreSanitisedAndUnique() {
        #expect(FileNames.sanitized(" a/b\\c:d*e?f\"g<h>i|j ") == "a_b_c_d_e_f_g_h_i_j")
        #expect(FileNames.sanitized("  ") == "Untitled")
        #expect(FileNames.sanitized(".hidden") == "hidden")
        #expect(FileNames.unique(["A", "a", "B", "A", "A (2)"]) == ["A", "a (2)", "B", "A (3)", "A (2) (2)"])
    }

    @Test func archiveOpensAndWritesASampleWhenAsked() throws {
        let fixture = try ExportFixture()
        let (document, _) = try export(fixture)
        let data = try ExportPackage.archive(for: document)
        #expect(try ZipReader.files(in: data).map(\.path).count == 5)
        if let directory = ProcessInfo.processInfo.environment["SINCE_SAMPLE_EXPORT_DIR"] {
            let url = URL(fileURLWithPath: directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try data.write(to: url.appending(path: ExportPackage.fileName(projectName: nil, on: LocalDay(year: 2026, month: 11, day: 30))))
        }
    }
}

/// Exports from before 0.6.3 carry the removed project icon; it is ignored.
@Test func aProjectWithTheOldIconKeyStillDecodes() throws {
    let json = """
    {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Cola","colorIndex":2,"symbolName":"bolt.fill",
     "sortIndex":0,"tracksTime":false,"isArchived":false,"createdAt":"2026-11-01T09:00:00+08:00",
     "fields":[],"entries":[]}
    """
    let project = try JSONDecoder().decode(ExportProject.self, from: Data(json.utf8))
    #expect(project.name == "Cola")
}
