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
        // The view must be gone before this test's container is released: a live EntrySheet
        // reading models of a released container crashes the whole test process.
        weak var mounted: UIHostingController<EntrySheet>?
        do {
            let hosting = UIHostingController(rootView: EntrySheet(entry: entry))
            mounted = hosting
            window.rootViewController = hosting
        }
        window.makeKeyAndVisible()
        // The number box must actually be on screen, showing the rounded value, or the test proves nothing.
        let rendered = try await Self.eventually { Self.textFields(in: window).contains { $0.text == "38.6" } }
        #expect(rendered, "the number control rendered with the stored value rounded to one decimal")

        window.rootViewController = UIViewController()   // the sheet disappears, as on "Done"
        let gone = try await Self.eventually { Self.textFields(in: window).isEmpty }
        #expect(gone)
        await Task.yield()   // let the controls' onDisappear commits run
        window.isHidden = true
        window.rootViewController = nil
        let released = try await Self.eventually { mounted == nil }
        #expect(released, "the entry sheet was torn down")

        #expect(entries.input(for: temperature, in: entry) == .number(38.55))
        #expect(entries.input(for: notes, in: entry) == nil)
        #expect(Set((entry.values ?? []).map(\.id)) == rowIDs)
        #expect(entry.values?.count == 1)
        withExtendedLifetime(container) {}
    }

    private static func textFields(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap { textFields(in: $0) }
    }

    /// Polls until `condition` holds (or 10 s pass) instead of sleeping a fixed time.
    private static func eventually(_ condition: () -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private static func makeWindow() -> UIWindow? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        return UIWindow(windowScene: scene)
    }
}
