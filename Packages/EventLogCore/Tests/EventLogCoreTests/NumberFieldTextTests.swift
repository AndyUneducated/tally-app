import Foundation
import Testing
@testable import EventLogCore

@Suite struct NumberFieldTextTests {
    private let en = Locale(identifier: "en_US")

    @Test func untouchedTextNeverWritesEvenWhenDisplayIsRounded() {
        // 38.55 shows as "38.6" with one decimal; opening and closing must not write that back.
        var state = NumberFieldText(stored: 38.55, decimals: 1, locale: en)
        #expect(state.text == "38.6")
        #expect(state.commit(stored: 38.55) == .none)
        #expect(state.hasInvalidText == false)
        #expect(state.isDirty == false)
    }

    @Test func parseableEditsTrackTheText() {
        var state = NumberFieldText(stored: nil, decimals: 1, locale: en)
        #expect(state.userEdited("5") == .set(5))
        #expect(state.userEdited("5.") == .set(5))
        #expect(state.userEdited("5.25") == .set(5.25))
    }

    @Test func emptyingTheBoxClearsAtOnce() {
        var state = NumberFieldText(stored: 5, decimals: 1, locale: en)
        #expect(state.userEdited("") == .clear)
        #expect(state.userEdited("  ") == .clear)
        #expect(state.hasInvalidText == false)
    }

    @Test func junkLeavesTheValueAndMarksTheFieldInvalid() {
        var state = NumberFieldText(stored: nil, decimals: 1, locale: en)
        #expect(state.userEdited("5") == .set(5))
        #expect(state.userEdited("5x") == .none)
        #expect(state.hasInvalidText)
        #expect(state.userEdited(".") == .none)
        #expect(state.hasInvalidText)
        #expect(state.userEdited("6") == .set(6))
        #expect(state.hasInvalidText == false)
    }

    @Test func commitOfJunkRestoresTheStoredDisplayAndWritesNothing() {
        var state = NumberFieldText(stored: 38.5, decimals: 1, locale: en)
        _ = state.userEdited("38.5x")
        #expect(state.commit(stored: 38.5) == .none)
        #expect(state.text == "38.5")
        #expect(state.hasInvalidText == false)
    }

    @Test func commitOfAnEditFormatsAndReportsIt() {
        var state = NumberFieldText(stored: nil, decimals: 2, locale: en)
        _ = state.userEdited("7")
        #expect(state.commit(stored: 7) == .set(7))
        #expect(state.text == "7.00")
        #expect(state.commit(stored: 7) == .none)   // clean again
    }

    @Test func commitOfEmptiedTextClears() {
        var state = NumberFieldText(stored: 3, decimals: 0, locale: en)
        _ = state.userEdited("")
        #expect(state.commit(stored: nil) == .clear)
        #expect(state.text == "")
    }

    @Test func resetShowsTheStoredValueAndDropsEdits() {
        var state = NumberFieldText(stored: 1, decimals: 1, locale: en)
        _ = state.userEdited("9x")
        state.reset(to: 2)
        #expect(state.text == "2.0")
        #expect(state.isDirty == false)
    }

    // MARK: - Sign toggle (the decimal pad has no minus key)

    @Test func toggleSignNegatesAndCountsAsAnEdit() {
        var state = NumberFieldText(stored: 5, decimals: 1, locale: en)
        #expect(state.text == "5.0")
        #expect(state.toggleSign() == .set(-5))
        #expect(state.text == "-5.0")
        #expect(state.isDirty)
        #expect(state.toggleSign() == .set(5))
        #expect(state.text == "5.0")
        #expect(state.commit(stored: 5) == .set(5))
    }

    @Test func toggleSignOnAnEmptyBoxStartsANegativeNumber() {
        var state = NumberFieldText(stored: nil, decimals: 0, locale: en)
        #expect(state.toggleSign() == .none)   // "-" alone is not a number yet
        #expect(state.text == "-")
        #expect(state.hasInvalidText)
        #expect(state.userEdited("-3") == .set(-3))
        #expect(state.hasInvalidText == false)
        #expect(state.toggleSign() == .set(3))
        #expect(state.text == "3")
        _ = state.userEdited("-")
        #expect(state.toggleSign() == .clear)   // "-" toggles back to an empty box
        #expect(state.text == "")
    }

    @Test func toggleSignKeepsSurroundingSpaceOut() {
        var state = NumberFieldText(stored: nil, decimals: 1, locale: en)
        _ = state.userEdited("  2.5 ")
        #expect(state.toggleSign() == .set(-2.5))
        #expect(state.text == "-2.5")
    }
}
