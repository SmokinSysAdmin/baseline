import XCTest
@testable import Baseline

/// Fixture ledger shared by every test below:
///
/// | name | accountID | categoryID | kind    | amount | date        | note      | payee          |
/// |------|-----------|------------|---------|--------|-------------|-----------|----------------|
/// | t1   | accountA  | categoryA  | expense | 1000   | 2027-03-05  | "Coffee"  | "Blue Bottle"  |
/// | t2   | accountB  | categoryB  | income  | 5000   | 2027-03-10  | "Paycheck"| "Employer Inc" |
/// | t3   | accountA  | categoryB  | expense | 2000   | 2027-03-15  | ""        | "Café Central" |
///
/// Expected memberships below are read directly off this table, never
/// derived by running `TransactionFilter` itself.
final class TransactionFilterTests: XCTestCase {
    private let filter = TransactionFilter()
    private let calendar = TestCalendar.utc

    private let accountA = UUID()
    private let accountB = UUID()
    private let categoryA = UUID()
    private let categoryB = UUID()

    private lazy var t1 = SnapshotFixtures.makeTransaction(
        amount: Money(minorUnits: 1_000), kind: .expense,
        date: TestCalendar.date(2027, 3, 5, calendar: calendar),
        note: "Coffee", payee: "Blue Bottle", accountID: accountA, categoryID: categoryA
    )
    private lazy var t2 = SnapshotFixtures.makeTransaction(
        amount: Money(minorUnits: 5_000), kind: .income,
        date: TestCalendar.date(2027, 3, 10, calendar: calendar),
        note: "Paycheck", payee: "Employer Inc", accountID: accountB, categoryID: categoryB
    )
    private lazy var t3 = SnapshotFixtures.makeTransaction(
        amount: Money(minorUnits: 2_000), kind: .expense,
        date: TestCalendar.date(2027, 3, 15, calendar: calendar),
        note: "", payee: "Café Central", accountID: accountA, categoryID: categoryB
    )

    private lazy var ledger = [t1, t2, t3]

    // MARK: - Account axis in isolation

    func testAccountIDsAxisKeepsOnlyMatchingAccounts() {
        let criteria = TransactionFilterCriteria(accountIDs: [accountA])
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t1, t3])
    }

    // MARK: - Category axis in isolation

    func testCategoryIDsAxisKeepsOnlyMatchingCategories() {
        let criteria = TransactionFilterCriteria(categoryIDs: [categoryA])
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t1])
    }

    // MARK: - Kind axis in isolation

    func testKindsAxisKeepsOnlyMatchingKinds() {
        let criteria = TransactionFilterCriteria(kinds: [.income])
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t2])
    }

    // MARK: - Reconciled axis in isolation

    func testReconciledAxisKeepsOnlyLinesInThatState() {
        let waiting = TransactionSnapshot(
            amount: Money(minorUnits: 700), kind: .expense,
            date: TestCalendar.date(2027, 3, 20, calendar: calendar), isReconciled: false
        )
        let lines = ledger + [waiting]
        XCTAssertEqual(filter.apply(TransactionFilterCriteria(reconciled: false), to: lines), [waiting])
        XCTAssertEqual(filter.apply(TransactionFilterCriteria(reconciled: true), to: lines), ledger)
        XCTAssertFalse(TransactionFilterCriteria(reconciled: false).isEmpty)
    }

    // MARK: - minAmount axis, inclusive boundary

    func testMinAmountAxisIsInclusiveOfTheBoundary() {
        // t3's amount (2000) equals the bound exactly and must be kept.
        let criteria = TransactionFilterCriteria(minAmount: Money(minorUnits: 2_000))
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t2, t3])
    }

    // MARK: - maxAmount axis, inclusive boundary

    func testMaxAmountAxisIsInclusiveOfTheBoundary() {
        // t3's amount (2000) equals the bound exactly and must be kept.
        let criteria = TransactionFilterCriteria(maxAmount: Money(minorUnits: 2_000))
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t1, t3])
    }

    // MARK: - dateRange axis in isolation

    func testDateRangeAxisKeepsOnlyTransactionsInsideTheRange() {
        let dateRange = DateRange(
            start: TestCalendar.date(2027, 3, 10, calendar: calendar),
            end: TestCalendar.date(2027, 3, 11, calendar: calendar)
        )
        let criteria = TransactionFilterCriteria(dateRange: dateRange)
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t2])
    }

    // MARK: - searchText axis in isolation

    func testSearchTextAxisMatchesNote() {
        let criteria = TransactionFilterCriteria(searchText: "coffee")
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t1])
    }

    func testSearchTextAxisMatchesPayeeAsWellAsNote() {
        let criteria = TransactionFilterCriteria(searchText: "Bottle")
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t1])
    }

    func testSearchTextIsCaseInsensitive() {
        let criteria = TransactionFilterCriteria(searchText: "PAYCHECK")
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t2])
    }

    func testSearchTextIsDiacriticInsensitive() {
        // "cafe" (unaccented) must still find "Café Central".
        let criteria = TransactionFilterCriteria(searchText: "cafe")
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t3])
    }

    func testSearchTextWithNoMatchProducesAnEmptyArray() {
        let criteria = TransactionFilterCriteria(searchText: "nonexistent-merchant-xyz")
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [])
    }

    // MARK: - Combined criteria AND correctly

    func testCombinedCriteriaAreANDedTogetherNotOred() {
        // t1 matches accountA and .expense (2 of 3 axes) but its category is
        // categoryA, not categoryB -- it must be excluded. t3 matches all
        // three axes and must be the only result.
        let criteria = TransactionFilterCriteria(
            accountIDs: [accountA],
            categoryIDs: [categoryB],
            kinds: [.expense]
        )
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [t3])
        XCTAssertFalse(result.contains(t1))
    }

    // MARK: - Empty criteria

    func testEmptyCriteriaReturnsTheInputUnchanged() {
        let result = filter.apply(TransactionFilterCriteria(), to: ledger)
        XCTAssertEqual(result, ledger)
    }

    func testDefaultCriteriaIsEmpty() {
        XCTAssertTrue(TransactionFilterCriteria().isEmpty)
    }

    func testNonDefaultCriteriaIsNotEmpty() {
        XCTAssertFalse(TransactionFilterCriteria(searchText: "x").isEmpty)
    }

    // MARK: - No matches at all

    func testNoMatchesProducesAnEmptyArray() {
        let criteria = TransactionFilterCriteria(accountIDs: [UUID()])
        let result = filter.apply(criteria, to: ledger)
        XCTAssertEqual(result, [])
    }
}
