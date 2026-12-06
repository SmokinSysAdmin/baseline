import XCTest
@testable import Baseline

/// Every total, net, and savings rate below is hand-computed from the
/// fixture amounts. Savings-rate divisions are cross-checked with Python:
/// `1500/1500 == 1.0`, `-400/500 == -0.8`, `1200/2000 == 0.6`,
/// `250/1000 == 0.25`. None of these values are derived by running
/// `CashflowSummaryCalculator` itself.
final class CashflowSummaryCalculatorTests: XCTestCase {
    private let calculator = CashflowSummaryCalculator()
    private let calendar = TestCalendar.utc

    /// Q1 2027, half-open: `[2027-01-01, 2027-04-01)`.
    private var range: DateRange {
        DateRange(
            start: TestCalendar.date(2027, 1, 1, calendar: calendar),
            end: TestCalendar.date(2027, 4, 1, calendar: calendar)
        )
    }

    private var midMonth: Date { TestCalendar.date(2027, 2, 15, calendar: calendar) }

    // MARK: - summary: income only

    func testIncomeOnlyProducesFullIncomeAndSavingsRateOfOne() throws {
        let a = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 1_000), kind: .income, date: midMonth)
        let b = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 500), kind: .income, date: midMonth)
        let result = calculator.summary(transactions: [a, b], in: range)

        XCTAssertEqual(result.income, Money(minorUnits: 1_500))
        XCTAssertEqual(result.expenses, .zero)
        XCTAssertEqual(result.net, Money(minorUnits: 1_500))
        XCTAssertEqual(try XCTUnwrap(result.savingsRate), 1.0, accuracy: 0.0001)
    }

    // MARK: - summary: expenses only

    func testExpensesOnlyProducesZeroIncomeAndNilSavingsRate() {
        let a = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 300), kind: .expense, date: midMonth)
        let b = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 200), kind: .expense, date: midMonth)
        let result = calculator.summary(transactions: [a, b], in: range)

        XCTAssertEqual(result.income, .zero)
        XCTAssertEqual(result.expenses, Money(minorUnits: 500))
        XCTAssertEqual(result.net, Money(minorUnits: -500))
        // Income is zero: a rate against zero income is meaningless, so
        // this must be `nil`, not `0`.
        XCTAssertNil(result.savingsRate)
    }

    // MARK: - summary: mixed, positive net

    func testMixedTransactionsWithPositiveNet() throws {
        // $20.00 income - $8.00 expense = $12.00 net; rate 1200/2000 = 0.6.
        let income = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 2_000), kind: .income, date: midMonth)
        let expense = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 800), kind: .expense, date: midMonth)
        let result = calculator.summary(transactions: [income, expense], in: range)

        XCTAssertEqual(result.net, Money(minorUnits: 1_200))
        XCTAssertEqual(try XCTUnwrap(result.savingsRate), 0.6, accuracy: 0.0001)
    }

    // MARK: - summary: mixed, negative net

    func testMixedTransactionsWithNegativeNet() throws {
        // $5.00 income - $9.00 expense = -$4.00 net; rate -400/500 = -0.8.
        let income = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 500), kind: .income, date: midMonth)
        let expense = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 900), kind: .expense, date: midMonth)
        let result = calculator.summary(transactions: [income, expense], in: range)

        XCTAssertEqual(result.net, Money(minorUnits: -400))
        XCTAssertEqual(try XCTUnwrap(result.savingsRate), -0.8, accuracy: 0.0001)
    }

    // MARK: - Sign convention: expenses is a positive magnitude

    func testExpensesIsAlwaysAPositiveMagnitudeNeverNegated() {
        // Convention: `expenses` is a magnitude, exactly like `Money` and
        // `TransactionSnapshot.amount` -- direction lives in the field
        // name, not the sign of the stored value.
        let expense = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 300), kind: .expense, date: midMonth)
        let result = calculator.summary(transactions: [expense], in: range)
        XCTAssertEqual(result.expenses, Money(minorUnits: 300))
        XCTAssertFalse(result.expenses.isNegative)
    }

    // MARK: - savingsRate: income 1000, net 250 -> 0.25

    func testSavingsRateForIncomeOneThousandAndNetTwoHundredFifty() throws {
        // expenses = income - net = 1000 - 250 = 750.
        let income = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 1_000), kind: .income, date: midMonth)
        let expense = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 750), kind: .expense, date: midMonth)
        let result = calculator.summary(transactions: [income, expense], in: range)

        XCTAssertEqual(result.net, Money(minorUnits: 250))
        XCTAssertEqual(try XCTUnwrap(result.savingsRate), 0.25, accuracy: 0.0001)
    }

    // MARK: - savingsRate: nil specifically when income is zero

    func testSavingsRateIsNilWhenIncomeIsZeroEvenWithNoExpensesEither() {
        let result = calculator.summary(transactions: [], in: range)
        XCTAssertNil(result.savingsRate)
    }

    // MARK: - summary: zero transactions

    func testZeroTransactionsProduceAllZeroTotalsAndNilRate() {
        let result = calculator.summary(transactions: [], in: range)
        XCTAssertEqual(result.income, .zero)
        XCTAssertEqual(result.expenses, .zero)
        XCTAssertEqual(result.net, .zero)
        XCTAssertNil(result.savingsRate)
    }

    // MARK: - buckets: gap-filling

    func testMonthlyBucketsOverThreeMonthsGapFillsTheEmptyMiddleMonth() {
        // January has income only, March has expense only, February has
        // nothing -- the middle bucket must still appear, zeroed out.
        let january = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .income,
            date: TestCalendar.date(2027, 1, 15, calendar: calendar)
        )
        let march = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 400), kind: .expense,
            date: TestCalendar.date(2027, 3, 10, calendar: calendar)
        )
        let buckets = calculator.buckets(transactions: [january, march], in: range, scope: .month, calendar: calendar)

        XCTAssertEqual(buckets.count, 3)

        XCTAssertEqual(buckets[0].summary.income, Money(minorUnits: 1_000))
        XCTAssertEqual(buckets[0].summary.expenses, .zero)
        XCTAssertEqual(buckets[0].summary.net, Money(minorUnits: 1_000))

        // The gap-fill assertion: February has zero transactions but still
        // produces a real, zeroed bucket rather than being skipped.
        XCTAssertEqual(buckets[1].summary.income, .zero)
        XCTAssertEqual(buckets[1].summary.expenses, .zero)
        XCTAssertEqual(buckets[1].summary.net, .zero)
        XCTAssertNil(buckets[1].summary.savingsRate)

        XCTAssertEqual(buckets[2].summary.income, .zero)
        XCTAssertEqual(buckets[2].summary.expenses, Money(minorUnits: 400))
        XCTAssertEqual(buckets[2].summary.net, Money(minorUnits: -400))
    }

    func testMonthlyBucketsAreSortedAscendingByPeriodStart() {
        let buckets = calculator.buckets(transactions: [], in: range, scope: .month, calendar: calendar)
        let starts = buckets.map { $0.range.start }
        XCTAssertEqual(starts, starts.sorted())
        XCTAssertEqual(starts, [
            TestCalendar.date(2027, 1, 1, calendar: calendar),
            TestCalendar.date(2027, 2, 1, calendar: calendar),
            TestCalendar.date(2027, 3, 1, calendar: calendar),
        ])
    }

    func testEachBucketsNetEqualsItsOwnIncomeMinusExpenses() {
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 900), kind: .income,
            date: TestCalendar.date(2027, 2, 5, calendar: calendar)
        )
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 300), kind: .expense,
            date: TestCalendar.date(2027, 2, 20, calendar: calendar)
        )
        let buckets = calculator.buckets(transactions: [income, expense], in: range, scope: .month, calendar: calendar)
        let february = buckets[1]
        XCTAssertEqual(february.summary.net, february.summary.income - february.summary.expenses)
        XCTAssertEqual(february.summary.net, Money(minorUnits: 600))
    }
}
