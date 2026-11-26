import Testing
@testable import EventLogCore

@Test func unsetDurationStartsCollapsedAtZero() {
    let entry = DurationEntry(stored: nil)
    #expect(!entry.isRevealed)
    #expect(entry.hours == 0 && entry.minutes == 0)
}

@Test func storedDurationStartsRevealedWithItsWheels() {
    let entry = DurationEntry(stored: 135)
    #expect(entry.isRevealed)
    #expect(entry.hours == 2 && entry.minutes == 15)
}

@Test func revealingWritesNothing() {
    var entry = DurationEntry(stored: nil)
    entry.reveal()
    #expect(entry.isRevealed)
    #expect(entry.hours == 0 && entry.minutes == 0)
}

@Test func firstMoveOffZeroWritesTheTotal() {
    var entry = DurationEntry(stored: nil)
    entry.reveal()
    #expect(entry.setWheels(hours: 2, minutes: 0) == .set(120))
    #expect(entry.setWheels(hours: 2, minutes: 30) == .set(150))
}

@Test func backToZeroWhileRevealedClearsButStaysRevealed() {
    var entry = DurationEntry(stored: 90)
    #expect(entry.setWheels(hours: 0, minutes: 0) == .clear)
    #expect(entry.isRevealed)
}

@Test func clearUnsetsAndCollapses() {
    var entry = DurationEntry(stored: 90)
    #expect(entry.clear() == .clear)
    #expect(!entry.isRevealed)
    #expect(entry.hours == 0 && entry.minutes == 0)
}
