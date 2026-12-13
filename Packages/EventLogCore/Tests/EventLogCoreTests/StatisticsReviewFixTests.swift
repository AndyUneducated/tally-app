import Foundation
import SwiftData
import Testing
@testable import EventLogCore

/// Fixes from the 0.3 math review: each test failed (or crashed) before its fix.
@MainActor
struct StatisticsReviewFixTests {
    // MARK: 1–2. Out-of-range ratings and durations

    @Test func snapshotDropsRatingsOutsideTheScaleAndImpossibleDurations() throws {
        let context = ModelContext(try Store.container(inMemory: true))
        let projects = ProjectService(context: context), log = EntryService(context: context)
        let p = try projects.createProject(name: "P")
        let stars = try projects.addField(to: p, name: "Stars", type: .rating)    // max 5
        let wait = try projects.addField(to: p, name: "Wait", type: .duration)
        let samples: [(Double?, Double?)] = [(4, 30), (8, -5), (1e300, 2e7), (2.5, 1e7), (0, 0)]
        // Written straight into the model, as a build before 0.6.12 could (EntryService now
        // refuses these values): the statistics must still leave them out.
        func storeRaw(_ n: Double, _ field: FieldDefinition, _ entry: Entry) {
            let value = FieldValue()
            context.insert(value)
            value.entry = entry
            value.field = field
            value.number = n
        }
        for (rating, minutes) in samples {
            let e = try log.logPast(p, on: day(20261101))
            if let rating { storeRaw(rating, stars, e) }
            if let minutes { storeRaw(minutes, wait, e) }
        }
        try context.save()
        let snapshot = StatisticsSnapshot(project: p)
        let ratings = snapshot.entries.compactMap { $0.values[stars.id] }
        let waits = snapshot.entries.compactMap { $0.values[wait.id] }
        #expect(ratings == [.number(4)])
        #expect(Set(waits.map { if case .number(let n) = $0 { n } else { -1 } }) == [30, 1e7, 0])
    }

    @Test func ratingStatisticsAgreeWhenValuesExceedTheMaximum() throws {
        let stars = field("Stars", .rating, ratingMax: 5)
        let wait = field("Wait", .duration, sort: 1)
        let list = [entry(20261101, [stars.id: .number(4), wait.id: .number(1e300)]),
                    entry(20261102, [stars.id: .number(8), wait.id: .number(20)]),
                    entry(20261103, [stars.id: .number(1e300)]),
                    entry(20261104, [stars.id: .number(-.greatestFiniteMagnitude)])]
        let s = stats(list, fields: [stars, wait])          // no trap
        let f = try #require(s.fields.first)
        #expect(f.filled == 1)
        #expect(f.numeric?.mean == 4)
        #expect(f.ratingDistribution.reduce(0, +) == f.filled)
        let w = try #require(s.fields.last)
        #expect(w.filled == 1 && w.numeric?.max == 20)
    }

    @Test func durationTextNeverTraps() {
        #expect(!DurationText.format(minutes: 1e300).isEmpty)
        #expect(!DurationText.format(minutes: -.infinity).isEmpty)
        #expect(!DurationText.format(minutes: .nan).isEmpty)
        #expect(StatisticsText.clampedInt(1e300) == StatisticsText.clampedInt(1e20))
        #expect(StatisticsText.clampedInt(.nan) == 0)
        #expect(StatisticsText.clampedInt(4.6) == 5)
    }

    @Test func importSkipsValuesOutsideTheCSVRules() throws {
        let rating = UUID(), count = UUID(), duration = UUID(), number = UUID()
        func f(_ id: UUID, _ type: FieldType, _ sort: Int) -> ExportField {
            ExportField(id: id, name: type.rawValue, type: type.rawValue, isRequired: false, isDisabled: false,
                        sortIndex: sort, unit: nil, decimals: 2, ratingMax: 5, options: [])
        }
        let cases: [(UUID, Double)] = [
            (rating, 3), (rating, 8), (rating, 2.5), (rating, 0),
            (count, 2), (count, -1), (count, 1.5),
            (duration, 90), (duration, -1), (duration, 2e7),
            (number, -12.5), (number, 1e13),
        ]
        let entries = cases.map { id, n in
            ExportEntry(id: UUID(), date: "2026-11-01", time: nil, createdAt: "2026-11-01T10:00:00.000+00:00",
                        values: [ExportValue(id: UUID(), fieldId: id, value: .number(n), labels: nil)])
        }
        let project = ExportProject(id: UUID(), name: "P", colorIndex: 0, sortIndex: 0, tracksTime: false,
                                    isArchived: false, createdAt: "2026-11-01T10:00:00.000+00:00",
                                    fields: [f(rating, .rating, 0), f(count, .count, 1), f(duration, .duration, 2), f(number, .number, 3)],
                                    entries: entries)
        let doc = ExportDocument(exportedAt: "2026-11-01T10:00:00.000+00:00", appVersion: nil, timeZone: nil, projects: [project])
        let summary = try ImportService(context: ModelContext(try Store.container(inMemory: true))).importArchive(doc)
        #expect(summary.newValues == 4)
        #expect(summary.skippedValues == 8)
    }

    // MARK: 3. Rounding and small frequencies

    @Test func meansKeepADecimalAndHalvesRoundAway() {
        let en = Locale(identifier: "en_US")
        #expect(StatisticsText.mean(10.5, decimals: 0, locale: en) == "10.5")
        #expect(StatisticsText.mean(10.25, decimals: 1, locale: en) == "10.3")
        #expect(StatisticsText.mean(3, decimals: 2, locale: en) == "3")
        #expect(StatisticsText.percent(1, of: 8, locale: en) == "13%")
        #expect(StatisticsText.percent(3, of: 8, locale: en) == "38%")
        #expect(StatisticsText.percent(1, of: 0, locale: en) == "–")
    }

    @Test func frequencyBelowOneIsNotShownAsZero() {
        let en = Locale(identifier: "en_US")
        #expect(StatisticsText.frequency(2.25, locale: en) == "2.3")
        #expect(StatisticsText.frequency(0.4, locale: en) == "0.4")
        #expect(StatisticsText.frequency(0.234, locale: en) == "0.23")
        #expect(StatisticsText.frequency(0.04, locale: en) == "<0.1")
    }

    // MARK: Duplicate values

    @Test func duplicateValuesForOneFieldArePickedDeterministically() throws {
        let context = ModelContext(try Store.container(inMemory: true))
        let projects = ProjectService(context: context), log = EntryService(context: context)
        let p = try projects.createProject(name: "P")
        let price = try projects.addField(to: p, name: "Price", type: .number)
        let e = try log.logPast(p, on: day(20261101))
        let ids = [UUID(), UUID(), UUID()]
        for (i, id) in ids.enumerated() {
            let v = FieldValue()
            v.id = id
            v.number = Double(i)
            context.insert(v)
            v.entry = e
            v.field = price
        }
        try context.save()
        let winner = ids.indices.max { ids[$0].uuidString < ids[$1].uuidString }!
        for _ in 0..<5 {
            #expect(StatisticsSnapshot(project: p).entries.first?.values[price.id] == .number(Double(winner)))
        }
    }
}

/// Only numbers take the monospaced font: units, words and date words stay proportional.
@Test func numberRunsSeparateNumbersFromWords() {
    typealias R = NumberRuns.Run
    #expect(NumberRuns.split("1,429.46\u{00A0}$") == [R(text: "1,429.46", isNumber: true), R(text: "\u{00A0}$", isNumber: false)])
    #expect(NumberRuns.split("13h 30m") == [R(text: "13", isNumber: true), R(text: "h ", isNumber: false),
                                            R(text: "30", isNumber: true), R(text: "m", isNumber: false)])
    #expect(NumberRuns.split("3.4/5") == [R(text: "3.4/5", isNumber: true)])
    #expect(NumberRuns.split("<0.1") == [R(text: "<", isNumber: false), R(text: "0.1", isNumber: true)])
    #expect(NumberRuns.split("12") == [R(text: "12", isNumber: true)])
}
