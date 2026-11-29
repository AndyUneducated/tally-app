import Foundation
import Testing
@testable import EventLogCore

// The detail tray: which field the collapsed tray offers, and whether "All n details" shows.

@Test func picksFirstOptionalFieldAndCountsAll() {
    let a = UUID(), b = UUID(), c = UUID()
    let p = TrayPlan(activeFields: [.init(id: a, isRequired: true), .init(id: b, isRequired: false), .init(id: c, isRequired: false)])
    #expect(p.quickFieldID == b); #expect(p.totalFields == 3); #expect(p.showsAllLink); #expect(!p.isStrip)
}

@Test func singleOptionalFieldHasNoAllLink() {
    let p = TrayPlan(activeFields: [.init(id: UUID(), isRequired: false)])
    #expect(p.quickFieldID != nil); #expect(!p.showsAllLink)
}

@Test func allRequiredShowsLinkWithoutQuickField() {
    let p = TrayPlan(activeFields: [.init(id: UUID(), isRequired: true)])
    #expect(p.quickFieldID == nil); #expect(p.showsAllLink)
}

@Test func noFieldsIsStrip() {
    let p = TrayPlan(activeFields: [])
    #expect(p.isStrip); #expect(!p.showsAllLink); #expect(p.quickFieldID == nil)
}
