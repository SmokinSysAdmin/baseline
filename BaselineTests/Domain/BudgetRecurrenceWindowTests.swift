import XCTest
@testable import Baseline

/// "Is this budget active in this month" is deceptively subtle: `isActive`
/// (the flag) and `isActive(in:)` (the method) interact with
/// `repeatsMonthly`, `endMonth`, and year-boundary rollover in ways that are
/// easy to get off-by-one on. This suite is kept separate from
/// `BudgetProgressCalculatorTests` specifically so this window logic gets
/// its own focused home.
///
/// Every case is exercised through `BudgetProgressCalculator.report`, since
/// "does a report come back at all" (`nil` vs. non-`nil`) is the
/// observable behavior every other calculator test relies on --
/// `BudgetSnapshot.isActive(in:)` itself is exhaustively covered here only
/// indirectly, through that same gate the calculator already uses. No
/// limits or transactions are needed for any of these budgets: a report
/// comes back (with a `nil` totalLimit and empty `lines`) whenever the
/// budget is active for the queried month, regardless of what it tracks.
final class BudgetRecurrenceWindowTests: XCTestCase {
    private let calculator = BudgetProgressCalculator()
    private let calendar = TestCalendar.utc

    private func isActive(_ budget: BudgetSnapshot, in month: MonthKey) -> Bool {
        calculator.report(for: budget, month: month, transactions: [], calendar: calendar) != nil
    }

    // MARK: - isActive flag overrides everything

    func testInactiveFlagMeansNeverActiveForAnyMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, repeatsMonthly: true, isActive: false)

        XCTAssertFalse(isActive(budget, in: startMonth))
        XCTAssertFalse(isActive(budget, in: startMonth.next))
        XCTAssertFalse(isActive(budget, in: MonthKey(year: 2030, month: 1)))
    }

    // MARK: - repeatsMonthly == true, no endMonth: indefinite

    func testRepeatingBudgetWithNoEndMonthIsInactiveBeforeStartMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: nil, repeatsMonthly: true)

        XCTAssertFalse(isActive(budget, in: startMonth.previous))
    }

    func testRepeatingBudgetWithNoEndMonthIsActiveAtStartMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: nil, repeatsMonthly: true)

        XCTAssertTrue(isActive(budget, in: startMonth))
    }

    func testRepeatingBudgetWithNoEndMonthIsActiveYearsLater() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: nil, repeatsMonthly: true)

        XCTAssertTrue(isActive(budget, in: MonthKey(year: 2035, month: 6)))
    }

    // MARK: - repeatsMonthly == true, with endMonth: inclusive bound

    func testRepeatingBudgetWithEndMonthIsActiveAtEndMonthInclusive() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let endMonth = MonthKey(year: 2027, month: 6)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: endMonth, repeatsMonthly: true)

        XCTAssertTrue(isActive(budget, in: endMonth))
    }

    func testRepeatingBudgetWithEndMonthIsInactiveTheMonthAfterEndMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let endMonth = MonthKey(year: 2027, month: 6)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: endMonth, repeatsMonthly: true)

        XCTAssertFalse(isActive(budget, in: endMonth.next))
    }

    // MARK: - repeatsMonthly == false: exactly startMonth, nothing else

    func testNonRepeatingBudgetIsActiveOnlyAtStartMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, repeatsMonthly: false)

        XCTAssertTrue(isActive(budget, in: startMonth))
    }

    func testNonRepeatingBudgetIsInactiveTheFollowingMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, repeatsMonthly: false)

        XCTAssertFalse(isActive(budget, in: startMonth.next))
    }

    func testNonRepeatingBudgetIsInactiveThePrecedingMonth() {
        let startMonth = MonthKey(year: 2027, month: 3)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, repeatsMonthly: false)

        XCTAssertFalse(isActive(budget, in: startMonth.previous))
    }

    // MARK: - Year boundary: Nov 2027 -> Feb 2028

    func testBudgetSpanningYearBoundaryIsActiveThroughoutDecemberAndJanuary() {
        let startMonth = MonthKey(year: 2027, month: 11)
        let endMonth = MonthKey(year: 2028, month: 2)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: endMonth, repeatsMonthly: true)

        XCTAssertTrue(isActive(budget, in: MonthKey(year: 2027, month: 12)), "December 2027 must be active")
        XCTAssertTrue(isActive(budget, in: MonthKey(year: 2028, month: 1)), "January 2028 must be active")
    }

    func testBudgetSpanningYearBoundaryIsInactiveJustOutsideTheWindow() {
        let startMonth = MonthKey(year: 2027, month: 11)
        let endMonth = MonthKey(year: 2028, month: 2)
        let budget = SnapshotFixtures.makeBudget(startMonth: startMonth, endMonth: endMonth, repeatsMonthly: true)

        XCTAssertFalse(isActive(budget, in: MonthKey(year: 2027, month: 10)), "October 2027 must be inactive")
        XCTAssertFalse(isActive(budget, in: MonthKey(year: 2028, month: 3)), "March 2028 must be inactive")
    }
}
