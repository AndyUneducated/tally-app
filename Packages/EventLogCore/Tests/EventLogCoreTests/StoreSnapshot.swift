import Foundation
import SwiftData
@testable import EventLogCore

/// Every attribute of every row, read through a FRESH context on the container (so nothing pending
/// in the app's context can show through), as sorted lines. Equal snapshots mean the store holds
/// exactly the same data.
@MainActor
struct StoreSnapshot: Equatable, CustomStringConvertible {
    let lines: [String]

    /// - Parameter millisecondDates: compare timestamps to the millisecond, the precision an
    ///   export keeps (`ExportDates.timestamp`).
    init(_ container: ModelContainer, millisecondDates: Bool = false) throws {
        let fresh = ModelContext(container)
        let utc = TimeZone(identifier: "UTC")!
        func t(_ date: Date) -> String {
            millisecondDates ? ExportDates.timestamp(date, in: utc) : "\(date.timeIntervalSince1970)"
        }
        var lines: [String] = []
        for p in try fresh.fetch(FetchDescriptor<Project>()) {
            lines.append("P \(p.id) name=\(p.name) color=\(p.colorIndex) symbol=\(p.symbolName ?? "nil") sort=\(p.sortIndex) "
                         + "tracksTime=\(p.tracksTime) predicts=\(p.predictsNext) reminds=\(p.remindsWhenOverdue) archived=\(p.isArchived) created=\(t(p.createdAt))")
        }
        for f in try fresh.fetch(FetchDescriptor<FieldDefinition>()) {
            let options = f.options.map { "\($0.id):\($0.label):\($0.isRemoved)" }.joined(separator: ",")
            lines.append("F \(f.id) project=\(f.project?.id.uuidString ?? "nil") name=\(f.name) type=\(f.typeRaw) "
                         + "required=\(f.isRequired) disabled=\(f.isDisabled) sort=\(f.sortIndex) unit=\(f.unit ?? "nil") "
                         + "decimals=\(f.decimals) ratingMax=\(f.ratingMax) options=[\(options)]")
        }
        for e in try fresh.fetch(FetchDescriptor<Entry>()) {
            lines.append("E \(e.id) project=\(e.project?.id.uuidString ?? "nil") day=\(e.dayKey) "
                         + "at=\(e.occurredAt.map(t) ?? "nil") created=\(t(e.createdAt))")
        }
        for v in try fresh.fetch(FetchDescriptor<FieldValue>()) {
            lines.append("V \(v.id) entry=\(v.entry?.id.uuidString ?? "nil") field=\(v.field?.id.uuidString ?? "nil") "
                         + "number=\(v.number.map { "\($0)" } ?? "nil") bool=\(v.bool.map { "\($0)" } ?? "nil") "
                         + "text=\(v.text ?? "nil") options=\(v.optionIDs.map(\.uuidString))")
        }
        self.lines = lines.sorted()
    }

    nonisolated var description: String { lines.joined(separator: "\n") }
}
