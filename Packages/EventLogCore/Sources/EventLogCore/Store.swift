import Foundation
import SwiftData

public enum Store {
    public static let appGroupID = "group.dev.eventlog.app"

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

    static func container(at url: URL) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// `EventLog.store` inside the App Group container; falls back to Application Support
    /// when the group container is unavailable (e.g. unsigned simulator builds).
    /// The app and the widget extension both call this with the default argument, so they resolve
    /// the same file as long as both carry the App Group entitlement.
    static func storeURL(
        groupContainer: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    ) throws -> URL {
        let directory: URL
        if let group = groupContainer {
            directory = group
        } else {
            directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "EventLog.store")
    }
}
