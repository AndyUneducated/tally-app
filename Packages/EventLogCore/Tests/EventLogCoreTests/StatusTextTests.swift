import Testing
@testable import EventLogCore

private func status(_ day: RelativeDay) -> StatusText {
    StatusText(relativeDay: day, todayWord: "Today", notYetWord: "Not yet") { $0 == 1 ? "day ago" : "days ago" }
}

@Test func daysAgoSplitsNumberFromWords() {
    #expect(status(.daysAgo(3)).parts == [.number("3"), .word("days ago")])
}

@Test func oneDayAgoUsesTheSingularWord() {
    #expect(status(.daysAgo(1)).parts == [.number("1"), .word("day ago")])
}

@Test func todayWithCountKeepsCountAsNumber() {
    #expect(status(.today(count: 2)).parts == [.word("Today"), .number("×2")])
}

@Test func todayOnceAndNeverAreWordsOnly() {
    #expect(status(.today(count: 1)).parts == [.word("Today")])
    #expect(status(.never).parts == [.word("Not yet")])
}

@Test func plainTextJoinsPartsForSpeech() {
    #expect(status(.daysAgo(3)).plainText == "3 days ago")
    #expect(status(.today(count: 2)).plainText == "Today ×2")
    #expect(status(.never).plainText == "Not yet")
}
