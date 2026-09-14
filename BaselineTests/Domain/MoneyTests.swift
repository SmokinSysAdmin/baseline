import XCTest
@testable import Baseline

/// Every expected value below is hand-computed from the definition of
/// `Money` (integer minor units, `scale == 2`), not derived by running the
/// implementation -- see the module header comment in `Money.swift` for the
/// rationale behind that design.
final class MoneyTests: XCTestCase {

    // MARK: - Zero

    func testZeroHasNoMinorUnitsAndIsZero() {
        XCTAssertEqual(Money.zero.minorUnits, 0)
        XCTAssertTrue(Money.zero.isZero)
    }

    // MARK: - Addition / subtraction

    func testAdditionSumsMinorUnits() {
        // $1.00 + $0.50 = $1.50
        let result = Money(minorUnits: 100) + Money(minorUnits: 50)
        XCTAssertEqual(result, Money(minorUnits: 150))
    }

    func testSubtractionDiffsMinorUnits() {
        // $1.50 - $0.50 = $1.00
        let result = Money(minorUnits: 150) - Money(minorUnits: 50)
        XCTAssertEqual(result, Money(minorUnits: 100))
    }

    func testSubtractionCanCrossZeroIntoNegative() {
        // $0.50 - $1.50 = -$1.00
        let result = Money(minorUnits: 50) - Money(minorUnits: 150)
        XCTAssertEqual(result, Money(minorUnits: -100))
        XCTAssertTrue(result.isNegative)
    }

    // MARK: - Multiplication

    func testMultiplicationByInt() {
        // $2.50 * 3 = $7.50
        XCTAssertEqual(Money(minorUnits: 250) * 3, Money(minorUnits: 750))
    }

    func testMultiplicationByZeroIsZero() {
        XCTAssertEqual(Money(minorUnits: 999) * 0, Money.zero)
    }

    func testMultiplicationByNegativeIntFlipsSign() {
        XCTAssertEqual(Money(minorUnits: 250) * -1, Money(minorUnits: -250))
    }

    // MARK: - negated / magnitude

    func testNegatedTwiceIsIdentity() {
        let original = Money(minorUnits: 500)
        XCTAssertEqual(original.negated.negated, original)
    }

    func testNegatedOfZeroIsZero() {
        XCTAssertEqual(Money.zero.negated, Money.zero)
    }

    func testMagnitudeOfNegativeIsPositive() {
        XCTAssertEqual(Money(minorUnits: -500).magnitude, Money(minorUnits: 500))
    }

    func testMagnitudeOfZeroIsZero() {
        XCTAssertEqual(Money.zero.magnitude, Money.zero)
    }

    // MARK: - Comparable

    func testComparableOrdersNegativeZeroPositive() {
        XCTAssertLessThan(Money(minorUnits: -100), Money.zero)
        XCTAssertLessThan(Money.zero, Money(minorUnits: 100))
        XCTAssertLessThan(Money(minorUnits: -100), Money(minorUnits: 100))
    }

    func testSortingAnArrayOfMoney() {
        let values = [Money(minorUnits: 300), Money(minorUnits: -50), Money.zero]
        let expected = [Money(minorUnits: -50), Money.zero, Money(minorUnits: 300)]
        XCTAssertEqual(values.sorted(), expected)
    }

    // MARK: - sum

    func testSumOfEmptyArrayIsZero() {
        XCTAssertEqual(Money.sum([]), Money.zero)
    }

    func testSumOfMixedSignValues() {
        // $1.00 + (-$0.30) + $0.20 = $0.90
        let values = [Money(minorUnits: 100), Money(minorUnits: -30), Money(minorUnits: 20)]
        XCTAssertEqual(Money.sum(values), Money(minorUnits: 90))
    }

    // MARK: - Exactness (the property that motivates integer minor units)

    func testAddingOneHundredTimesIsExact() {
        // Adding Money(minorUnits: 1) one hundred times must equal EXACTLY
        // Money(minorUnits: 100). This is the property a Double-backed
        // amount is not guaranteed to have: repeated binary-floating-point
        // addition of 0.01 accumulates rounding error such that summing one
        // hundred 0.01s does not reliably equal exactly 1.00. Integer minor
        // units make this exact by construction, so this assertion uses
        // plain XCTAssertEqual with no `accuracy:` tolerance.
        var total = Money.zero
        for _ in 0..<100 {
            total = total + Money(minorUnits: 1)
        }
        XCTAssertEqual(total, Money(minorUnits: 100))
    }

    // MARK: - decimalValue

    func testDecimalValueOfOneCent() {
        XCTAssertEqual(Money(minorUnits: 1).decimalValue, Decimal(string: "0.01")!)
    }

    func testDecimalValueOfLargerAmount() {
        // 123456 minor units = $1234.56
        XCTAssertEqual(Money(minorUnits: 123_456).decimalValue, Decimal(string: "1234.56")!)
    }

    func testDecimalValueOfNegativeAmount() {
        // -500 minor units = -$5.00
        XCTAssertEqual(Money(minorUnits: -500).decimalValue, Decimal(string: "-5.00")!)
    }

    // MARK: - fraction(of:)

    func testFractionOfNonZeroTotal() {
        // 25 of 100 = 0.25
        let fraction = Money(minorUnits: 25).fraction(of: Money(minorUnits: 100))
        XCTAssertEqual(fraction, 0.25, accuracy: 0.0001)
    }

    func testFractionOfZeroTotalIsExactlyZeroAndNotNaN() {
        let fraction = Money(minorUnits: 25).fraction(of: .zero)
        XCTAssertEqual(fraction, 0)
        XCTAssertFalse(fraction.isNaN)
    }

    // MARK: - Codable

    func testCodableRoundTrip() throws {
        let original = Money(minorUnits: 123_456)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Money.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    // MARK: - Hashable

    func testEqualValuesCollapseInASet() {
        let set: Set<Money> = [Money(minorUnits: 500), Money(minorUnits: 500)]
        XCTAssertEqual(set.count, 1)
    }
}
