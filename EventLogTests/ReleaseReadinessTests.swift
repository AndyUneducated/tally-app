import EventLogCore
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import EventLog

/// What App Store submission and the Tally rename depend on, checked against the built app bundle,
/// so a project regeneration or a stray edit cannot drop them unnoticed.
@MainActor
struct ReleaseReadinessTests {
    private let info = Bundle.main.infoDictionary ?? [:]

    @Test func identifiersAndNameAreTally() {
        #expect(Bundle.main.bundleIdentifier == "dev.tallyapp.app")
        #expect(info["CFBundleDisplayName"] as? String == "Tally")
        #expect(Store.appGroupID == "group.dev.tallyapp.app")
        let schemes = (info["CFBundleURLTypes"] as? [[String: Any]])?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        #expect(schemes == [LogLink.scheme])
    }

    @Test func exportComplianceIsAnswered() {
        #expect(info["ITSAppUsesNonExemptEncryption"] as? Bool == false)
    }

    /// An iPad app that multitasks must support all four orientations, or the upload is refused.
    @Test func iPadSupportsEveryOrientation() throws {
        // The raw file: on an iPhone `infoDictionary` leaves out the `~ipad` keys.
        let url = try #require(Bundle.main.url(forResource: "Info", withExtension: "plist"))
        let raw = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        let ipad = Set(raw["UISupportedInterfaceOrientations~ipad"] as? [String] ?? [])
        #expect(ipad == ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
                         "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"])
        #expect(raw["UISupportedInterfaceOrientations"] as? [String] == ["UIInterfaceOrientationPortrait"])
        #expect(Set(raw["UIDeviceFamily"] as? [Int] ?? []) == [1, 2])
    }

    /// The privacy manifests of the app and the widget declare the UserDefaults reasons the code
    /// needs (ITMS-91053 otherwise) and no tracking or collected data.
    @Test func privacyManifestsDeclareWhatTheCodeUses() throws {
        func manifest(_ bundle: Bundle) throws -> [String: Any] {
            let url = try #require(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
            return try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        }
        func reasons(_ plist: [String: Any], _ api: String = "UserDefaults") -> Set<String> {
            let types = plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
            return Set(types.filter { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategory\(api)" }
                .flatMap { $0["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [] })
        }
        let app = try manifest(.main)
        #expect(app["NSPrivacyTracking"] as? Bool == false)
        #expect((app["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        #expect(reasons(app) == ["CA92.1", "1C8F.1"])
        #expect(reasons(app, "FileTimestamp") == ["C617.1"])

        let widgetURL = try #require(Bundle.main.builtInPlugInsURL?.appending(path: "EventLogWidgets.appex"))
        let widget = try manifest(try #require(Bundle(url: widgetURL)))
        #expect(widget["NSPrivacyTracking"] as? Bool == false)
        #expect(reasons(widget) == ["1C8F.1"])
    }
}

/// A control writing a number beyond `FieldValueRange` (a stepper at the limit, a stale binding)
/// is refused: nothing is stored and the control shows the stored value again.
@MainActor
struct OutOfRangeWriteTests {
    @Test func refusedWriteShowsTheStoredValueAgain() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let projects = ProjectService(context: context)
        let entries = EntryService(context: context)
        let project = try projects.createProject(name: "Money")
        let amount = try projects.addField(to: project, name: "Amount", type: .number)
        let entry = try entries.logNow(project)
        try entries.setValue(.number(42), for: amount, in: entry)

        var inputs: [UUID: FieldInput] = [amount.id: .number(42)]
        var saved = 0, failed = 0
        let binding = EntryFieldWriter.binding(
            for: amount, in: entry,
            inputs: Binding(get: { inputs }, set: { inputs = $0 }),
            onSaved: { saved += 1 }, onFailed: { failed += 1 })

        binding.wrappedValue = .number(5e12)
        #expect(failed == 1 && saved == 0)
        #expect(inputs[amount.id] == .number(42), "the control shows what is stored")
        #expect(entries.input(for: amount, in: entry) == .number(42))

        binding.wrappedValue = .number(FieldValueRange.limit)
        #expect(saved == 1)
        #expect(entries.input(for: amount, in: entry) == .number(FieldValueRange.limit))
        withExtendedLifetime(container) {}
    }
}
