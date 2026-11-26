import Foundation
import Testing
@testable import EventLogCore

@Suite struct NumberParsingTests {
    @Test func parsesByLocale() {
        #expect(NumberParsing.parse("68.5", locale: Locale(identifier: "en_US")) == 68.5)
        #expect(NumberParsing.parse("68,5", locale: Locale(identifier: "de_DE")) == 68.5)
        #expect(NumberParsing.parse("1,234.5", locale: Locale(identifier: "en_US")) == 1234.5)
        #expect(NumberParsing.parse(" -3 ", locale: Locale(identifier: "zh_CN")) == -3)
    }

    @Test func rejectsNonNumbers() {
        for bad in ["", "   ", "abc", "12abc", "--1", "1.2.3"] {
            #expect(NumberParsing.parse(bad, locale: Locale(identifier: "en_US")) == nil)
        }
    }

    @Test func rejectsNonFiniteValues() {
        for bad in ["NaN", "inf", "∞", "1e999"] {
            #expect(NumberParsing.parse(bad, locale: Locale(identifier: "en_US")) == nil)
        }
    }

    @Test func formatsWithDecimals() {
        #expect(NumberParsing.format(68, decimals: 0, locale: Locale(identifier: "en_US")) == "68")
        #expect(NumberParsing.format(68.5, decimals: 2, locale: Locale(identifier: "en_US")) == "68.50")
    }

    @Test func formatUsesLocaleSeparatorAndNoGrouping() {
        #expect(NumberParsing.format(1234.5, decimals: 1, locale: Locale(identifier: "de_DE")) == "1234,5")
    }

    @Test func formatOutputParsesBack() {
        let locale = Locale(identifier: "de_DE")
        let text = NumberParsing.format(-12.25, decimals: 2, locale: locale)
        #expect(NumberParsing.parse(text, locale: locale) == -12.25)
    }
}
