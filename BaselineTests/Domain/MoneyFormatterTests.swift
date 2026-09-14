import XCTest
@testable import Baseline

/// These tests assert on *substrings* (e.g. `contains("12.50")`) rather
/// than a full exact string. ICU currency formatting can vary its symbol
/// placement and spacing (narrow no-break space vs. regular space, symbol
/// before/after the amount) between OS versions and minor ICU data
/// updates, even for the same fixed `Locale`/currency code pair. Asserting
/// on the exact full string would make this test a classic "passes on my
/// machine, flakes on the CI runner's OS image" trap; asserting on the
/// digits and sign we control is both sufficient and stable.
final class MoneyFormatterTests: XCTestCase {

    private let locale = Locale(identifier: "en_US")
    private let currencyCode = "USD"

    // MARK: - .none: never shows a sign, regardless of kind

    func testNoneStyleShowsNoSignForIncome() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .none)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .income)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertFalse(result.contains("-"))
        XCTAssertFalse(result.contains("+"))
    }

    func testNoneStyleShowsNoSignForExpense() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .none)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .expense)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertFalse(result.contains("-"))
        XCTAssertFalse(result.contains("+"))
    }

    // MARK: - .minusOnly: "-" for expense, nothing for income

    func testMinusOnlyStyleShowsNoPrefixForIncome() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .minusOnly)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .income)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertFalse(result.contains("-"))
        XCTAssertFalse(result.contains("+"))
    }

    func testMinusOnlyStyleShowsMinusForExpense() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .minusOnly)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .expense)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertTrue(result.contains("-"))
    }

    func testMinusOnlyStyleShowsNoSignForZero() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .minusOnly)
        let expenseResult = formatter.string(for: .zero, kind: .expense)
        let incomeResult = formatter.string(for: .zero, kind: .income)
        XCTAssertTrue(expenseResult.contains("0.00"))
        XCTAssertFalse(expenseResult.contains("-"))
        XCTAssertTrue(incomeResult.contains("0.00"))
        XCTAssertFalse(incomeResult.contains("-"))
    }

    // MARK: - .alwaysShowPlus: "+" for income, "-" for expense

    func testAlwaysShowPlusStyleShowsPlusForIncome() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .alwaysShowPlus)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .income)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertTrue(result.hasPrefix("+"))
        XCTAssertFalse(result.contains("-"))
    }

    func testAlwaysShowPlusStyleShowsMinusForExpense() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .alwaysShowPlus)
        let result = formatter.string(for: Money(minorUnits: 1250), kind: .expense)
        XCTAssertTrue(result.contains("12.50"))
        XCTAssertTrue(result.contains("-"))
        XCTAssertFalse(result.hasPrefix("+"))
    }

    func testAlwaysShowPlusStyleShowsNoSignForZero() {
        let formatter = MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .alwaysShowPlus)
        let expenseResult = formatter.string(for: .zero, kind: .expense)
        let incomeResult = formatter.string(for: .zero, kind: .income)
        XCTAssertTrue(expenseResult.contains("0.00"))
        XCTAssertFalse(expenseResult.contains("-"))
        XCTAssertFalse(expenseResult.contains("+"))
        XCTAssertTrue(incomeResult.contains("0.00"))
        XCTAssertFalse(incomeResult.contains("-"))
        XCTAssertFalse(incomeResult.contains("+"))
    }
}
