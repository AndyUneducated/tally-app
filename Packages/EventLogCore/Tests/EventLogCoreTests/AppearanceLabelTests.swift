import Foundation
import Testing
@testable import EventLogCore

// The VoiceOver names of the color swatches and icons are catalog keys built from values. They
// must be plain strings ("color.3"), never an interpolated literal (which becomes "color.%lld").
@Test func colorAndIconLabelKeysAreConcreteStrings() {
    #expect(ProjectAppearance.colorNameKey(3) == "color.3")
    #expect(ProjectAppearance.colorNameKey(13) == "color.3")
    #expect(ProjectAppearance.colorNameKey(-1) == "color.9")
    #expect(ProjectAppearance.iconNameKey("bolt.fill") == "icon.bolt.fill")
}

@Test func everyColorAndIconKeyIsInTheAppCatalogInBothLanguages() throws {
    // Tests/EventLogCoreTests/ -> repository root.
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appending(path: "EventLog/Localizable.xcstrings"))
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let strings = try #require(json["strings"] as? [String: Any])
    let keys = (0..<ProjectService.paletteCount).map(ProjectAppearance.colorNameKey)
        + ProjectAppearance.symbols.map(ProjectAppearance.iconNameKey)
    for key in keys {
        let entry = strings[key] as? [String: Any]
        let localizations = entry?["localizations"] as? [String: Any] ?? [:]
        #expect(localizations["en"] != nil, "\(key) has no English name")
        #expect(localizations["zh-Hans"] != nil, "\(key) has no Chinese name")
    }
}
