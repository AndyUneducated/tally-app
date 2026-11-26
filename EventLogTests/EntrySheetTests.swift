import EventLogCore
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import EventLog

@MainActor
struct EntrySheetTests {
    /// Opening the sheet on an entry whose number has more precision than the field shows, then
    /// closing it, must leave the stored value and the FieldValue rows untouched.
    @Test func openingAndClosingLeavesStoredNumbersExactlyAsTheyWere() async throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let projects = ProjectService(context: context)
        let entries = EntryService(context: context)
        let project = try projects.createProject(name: "Fever")
        let temperature = try projects.addField(to: project, name: "Temperature", type: .number)
        temperature.decimals = 1
        let notes = try projects.addField(to: project, name: "Notes", type: .text)
        let entry = try entries.logNow(project)
        try entries.setValue(.number(38.55), for: temperature, in: entry)
        let rowIDs = Set((entry.values ?? []).map(\.id))

        let window = try #require(Self.makeWindow())
        window.rootViewController = UIHostingController(rootView: EntrySheet(entry: entry))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(500))
        window.rootViewController = UIViewController()   // the sheet disappears, as on "Done"
        try await Task.sleep(for: .milliseconds(500))
        window.isHidden = true

        #expect(entries.input(for: temperature, in: entry) == .number(38.55))
        #expect(entries.input(for: notes, in: entry) == nil)
        #expect(Set((entry.values ?? []).map(\.id)) == rowIDs)
        #expect(entry.values?.count == 1)
    }

    private static func makeWindow() -> UIWindow? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        return UIWindow(windowScene: scene)
    }
}
