import XCTest
@testable import Baseline

/// The amount fields read what is typed as a person would write it.
final class MoneyFieldTextTests: XCTestCase {

    private func field(_ typed: String) -> MoneyFieldText {
        var field = MoneyFieldText()
        field.text = typed
        return field
    }

    func testAWholeNumberIsWholeUnits() {
        XCTAssertEqual(field("755").money, Money(minorUnits: 75_500))
    }

    func testDecimalsAreCents() {
        XCTAssertEqual(field("7.55").money, Money(minorUnits: 755))
        XCTAssertEqual(field("7.5").money, Money(minorUnits: 750))
        XCTAssertEqual(field("7.").money, Money(minorUnits: 700))
        XCTAssertEqual(field(".5").money, Money(minorUnits: 50))
    }

    func testACommaIsADecimalSeparatorToo() {
        XCTAssertEqual(field("12,30").money, Money(minorUnits: 1_230))
        XCTAssertEqual(field("12,30").text, "12,30")
    }

    func testOnlyTheFirstSeparatorAndTwoDecimalsAreKept() {
        XCTAssertEqual(field("1.2.3").text, "1.23")
        XCTAssertEqual(field("9.999").text, "9.99")
        XCTAssertEqual(field("9.999").money, Money(minorUnits: 999))
    }

    func testAnythingElseIsDropped() {
        XCTAssertEqual(field("$1 200-").text, "1200")
        XCTAssertEqual(field("").money, .zero)
    }

    func testSeedingShowsTheAmountAsItWouldBeTyped() {
        XCTAssertEqual(MoneyFieldText(money: Money(minorUnits: 75_500)).text, "755")
        XCTAssertEqual(MoneyFieldText(money: Money(minorUnits: 75_505)).text, "755.05")
        XCTAssertEqual(MoneyFieldText(money: Money(minorUnits: -1_250)).text, "12.50")
        XCTAssertEqual(MoneyFieldText().text, "")
    }
}
