import Testing
import Foundation
@testable import EventLogCore

private let en = Locale(identifier: "en_US")
private let zh = Locale(identifier: "zh_CN")

@Test func durationFormatsMinutesAsHoursAndMinutes() {
    #expect(DurationText.format(minutes: 90, locale: en) == "1h 30m")
    #expect(DurationText.format(minutes: 120, locale: en) == "2h")
    #expect(DurationText.format(minutes: 45, locale: en) == "45m")
    #expect(DurationText.format(minutes: 0, locale: en) == "0m")
}

@Test func durationInChineseUsesShortMinuteWord() {
    #expect(DurationText.format(minutes: 90, locale: zh) == "1小时30分")
    #expect(DurationText.format(minutes: 120, locale: zh) == "2小时")
    #expect(DurationText.format(minutes: 45, locale: zh) == "45分")
}

@Test func durationWheelItemsUseTheSameStyle() {
    #expect(DurationText.format(hours: 5, minutes: nil, locale: en) == "5h")
    #expect(DurationText.format(hours: nil, minutes: 7, locale: en) == "7m")
    #expect(DurationText.format(hours: 1, minutes: 30, locale: en) == "1h 30m")
    #expect(DurationText.format(hours: 0, minutes: 30, locale: en) == "0h 30m")
}
