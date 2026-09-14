import XCTest
@testable import Baseline

/// Every expected value below is hand-computed calculator-style: each
/// `append(digit:)` call shifts previously-typed digits left and adds the
/// new digit on the right, so the digits typed are read as a single
/// minor-units integer (see `MoneyInputBuffer`'s doc comment).
final class MoneyInputBufferTests: XCTestCase {

    private func buffer(appending digits: [Int]) -> MoneyInputBuffer {
        var buffer = MoneyInputBuffer()
        for digit in digits {
            buffer.append(digit: digit)
        }
        return buffer
    }

    // MARK: - Fresh buffer

    func testFreshBufferIsZero() {
        let buffer = MoneyInputBuffer()
        XCTAssertEqual(buffer.money, Money.zero)
        // "0.00": zero dollars, formatted with Money.scale == 2 fractional
        // digits and no currency symbol (MoneyInputBuffer is deliberately
        // locale-free; see its doc comment).
        XCTAssertEqual(buffer.displayText, "0.00")
    }

    // MARK: - Calculator-style digit entry

    func testAppendingDigitsBuildsAmountFromTheRight() {
        // 1 -> "1" -> 1 minor unit
        // 2 -> "12" -> 12 minor units
        // 5 -> "125" -> 125 minor units
        // 0 -> "1250" -> 1250 minor units = $12.50
        let buffer = buffer(appending: [1, 2, 5, 0])
        XCTAssertEqual(buffer.money, Money(minorUnits: 1250))
        XCTAssertEqual(buffer.displayText, "12.50")
    }

    func testAppendingSingleDigitFillsCentsOnly() {
        // A single "5" is 5 minor units = $0.05, not $5.00 -- calculator
        // semantics fill from the right.
        let buffer = buffer(appending: [5])
        XCTAssertEqual(buffer.money, Money(minorUnits: 5))
        XCTAssertEqual(buffer.displayText, "0.05")
    }

    // MARK: - deleteLast

    func testDeleteLastRemovesMostRecentDigit() {
        // 1,2,5,0 -> $12.50; deleting the trailing "0" leaves "125" = $1.25.
        var buffer = buffer(appending: [1, 2, 5, 0])
        buffer.deleteLast()
        XCTAssertEqual(buffer.money, Money(minorUnits: 125))
        XCTAssertEqual(buffer.displayText, "1.25")
    }

    func testDeleteLastOnEmptyBufferIsANoOp() {
        var buffer = MoneyInputBuffer()
        buffer.deleteLast()
        XCTAssertEqual(buffer, MoneyInputBuffer())
        XCTAssertEqual(buffer.money, Money.zero)
    }

    // MARK: - clear

    func testClearReturnsToZero() {
        var buffer = buffer(appending: [1, 2, 5, 0])
        buffer.clear()
        XCTAssertEqual(buffer, MoneyInputBuffer())
        XCTAssertEqual(buffer.money, Money.zero)
        XCTAssertEqual(buffer.displayText, "0.00")
    }

    // MARK: - Digit cap

    func testAppendingMoreThanTwelveDigitsIsCapped() {
        // Fill the buffer to exactly maxDigitCount (12) digits: "123456789123".
        let fullDigits = [1, 2, 3, 4, 5, 6, 7, 8, 9, 1, 2, 3]
        var buffer = buffer(appending: fullDigits)
        XCTAssertEqual(buffer.digits.count, MoneyInputBuffer.maxDigitCount)
        let beforeExtra = buffer.money

        // A 13th digit must be ignored: the buffer is unchanged.
        buffer.append(digit: 4)
        XCTAssertEqual(buffer.digits.count, MoneyInputBuffer.maxDigitCount)
        XCTAssertEqual(buffer.money, beforeExtra)
        XCTAssertEqual(buffer.money, Money(minorUnits: 123_456_789_123))
    }

    // MARK: - Invalid digits

    func testAppendDigitTenIsIgnored() {
        var buffer = MoneyInputBuffer()
        buffer.append(digit: 10)
        XCTAssertEqual(buffer, MoneyInputBuffer())
        XCTAssertEqual(buffer.money, Money.zero)
    }

    func testAppendDigitNegativeOneIsIgnored() {
        var buffer = MoneyInputBuffer()
        buffer.append(digit: -1)
        XCTAssertEqual(buffer, MoneyInputBuffer())
        XCTAssertEqual(buffer.money, Money.zero)
    }

    // MARK: - Leading zeros

    func testLeadingZerosDoNotDistortMoneyOrDisplayText() {
        // 0, 0, 7 -> "007" typed, which is 7 minor units = $0.07. The raw
        // digits string may contain leading zeros, but money/displayText
        // are derived from the parsed numeric value, so they are unaffected.
        let buffer = buffer(appending: [0, 0, 7])
        XCTAssertEqual(buffer.money, Money(minorUnits: 7))
        XCTAssertEqual(buffer.displayText, "0.07")
    }
}
