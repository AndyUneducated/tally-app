import Foundation
import SwiftData

public enum StoreError: Error, Equatable {
    /// The App Group container is missing (a signing or entitlement problem). Opening a private
    /// store instead would split the user's data between the app and the widget.
    case appGroupUnavailable
    /// The store file is there but empty: SQLite would silently start a new store in its place.
    case emptyFile
}

/// The store has no `VersionedSchema`: every change so far only added attributes with defaults (or
/// dropped one), which SwiftData migrates by itself, and a declared migration plan would refuse a
/// store of a shape it does not list. `SchemaTests` opens real stores of older versions and fails
/// when a model changes, until a store of that version is added. Never rename an attribute without
/// `@Attribute(originalName:)`: its values would be dropped silently.
public enum Store {
    public static let appGroupID = "group.dev.tallyapp.app"

    static let models: [any PersistentModel.Type] = [
        Project.self, FieldDefinition.self, Entry.self, FieldValue.self,
    ]

    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        if inMemory {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try ModelContainer(for: schema, configurations: [configuration])
        }
        return try container(at: try storeURL())
    }

    public static func container(at url: URL) throws -> ModelContainer {
        if isEmptyFile(at: url) {
            // The widget may be making the first store right now.
            Thread.sleep(forTimeInterval: 0.2)
            if isEmptyFile(at: url) { throw StoreError.emptyFile }
        }
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public static func isEmptyFile(at url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue == 0
    }

    /// `EventLog.store` inside the App Group container. Only where `fallbackAllowed` (the
    /// simulator, tests) does a missing group container fall back to Application Support; on a
    /// device it throws `StoreError.appGroupUnavailable` and the app shows its error screen.
    /// The app and the widget extension both call this with the default arguments, so they resolve
    /// the same file as long as both carry the App Group entitlement.
    public static func storeURL(
        groupContainer: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID),
        fallbackAllowed: Bool = Store.fallbackAllowed
    ) throws -> URL {
        let directory: URL
        if let group = groupContainer {
            directory = group
        } else if fallbackAllowed {
            directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
        } else {
            throw StoreError.appGroupUnavailable
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "EventLog.store")
    }

    /// True in the simulator (unsigned builds have no group container) and under tests.
    public static var fallbackAllowed: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #endif
    }
}
