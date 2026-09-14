import XCTest
@testable import Baseline

/// Every total and share below is hand-computed from the fixture amounts
/// (plain integer minor-unit addition, and division cross-checked with
/// Python: e.g. `5000/9000 + 3000/9000 + 1000/9000 == 1.0`), never derived
/// by running `CategoryBreakdownCalculator` itself.
final class CategoryBreakdownCalculatorTests: XCTestCase {
    private let calculator = CategoryBreakdownCalculator()
    private let calendar = TestCalendar.utc

    /// March 2027, half-open: `[2027-03-01, 2027-04-01)`.
    private var range: DateRange {
        DateRange(
            start: TestCalendar.date(2027, 3, 1, calendar: calendar),
            end: TestCalendar.date(2027, 4, 1, calendar: calendar)
        )
    }

    private var midMonth: Date { TestCalendar.date(2027, 3, 15, calendar: calendar) }

    // MARK: - Empty input

    func testEmptyTransactionsProduceZeroTotalAndNoSlices() {
        let result = calculator.breakdown(transactions: [], kind: .expense, in: range)
        XCTAssertEqual(result.total, .zero)
        XCTAssertTrue(result.slices.isEmpty)
    }

    // MARK: - Single category: share is exactly 1.0

    func testSingleCategoryHasShareExactlyOne() {
        let categoryID = UUID()
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth,
            categoryID: categoryID, categoryName: "Groceries"
        )
        let result = calculator.breakdown(transactions: [transaction], kind: .expense, in: range)
        XCTAssertEqual(result.total, Money(minorUnits: 1_000))
        XCTAssertEqual(result.slices.count, 1)
        XCTAssertEqual(result.slices[0].share, 1.0)
    }

    // MARK: - Three categories, sorted descending by amount

    func testThreeCategoriesSortedDescendingByAmount() {
        let rentID = UUID()
        let groceriesID = UUID()
        let funID = UUID()
        let rent = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 5_000), kind: .expense, date: midMonth, categoryID: rentID, categoryName: "Rent"
        )
        let groceries = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 3_000), kind: .expense, date: midMonth, categoryID: groceriesID, categoryName: "Groceries"
        )
        let fun = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: funID, categoryName: "Fun"
        )
        let result = calculator.breakdown(transactions: [groceries, rent, fun], kind: .expense, in: range)

        XCTAssertEqual(result.total, Money(minorUnits: 9_000))
        XCTAssertEqual(result.slices.map { $0.categoryName }, ["Rent", "Groceries", "Fun"])
        XCTAssertEqual(result.slices.map { $0.amount }, [
            Money(minorUnits: 5_000), Money(minorUnits: 3_000), Money(minorUnits: 1_000),
        ])
    }

    func testSharesOfThreeCategoriesSumToApproximatelyOne() {
        let rent = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 5_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Rent"
        )
        let groceries = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 3_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Groceries"
        )
        let fun = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Fun"
        )
        let result = calculator.breakdown(transactions: [rent, groceries, fun], kind: .expense, in: range)
        let shareSum = result.slices.reduce(0.0) { $0 + $1.share }
        // 5000/9000 + 3000/9000 + 1000/9000 == 1.0 (Python-verified).
        XCTAssertEqual(shareSum, 1.0, accuracy: 0.0001)
        // 5000/9000 == 0.555..., cross-checked with Python.
        XCTAssertEqual(result.slices[0].share, 0.5556, accuracy: 0.0001)
    }

    // MARK: - Kind filtering

    func testOnlyTheRequestedKindIsCounted() {
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Groceries"
        )
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 9_999), kind: .income, date: midMonth, categoryID: UUID(), categoryName: "Salary"
        )
        let result = calculator.breakdown(transactions: [expense, income], kind: .expense, in: range)
        XCTAssertEqual(result.total, Money(minorUnits: 1_000))
        XCTAssertEqual(result.slices.count, 1)
        XCTAssertEqual(result.slices[0].categoryName, "Groceries")
    }

    // MARK: - Range filtering, half-open boundary

    func testTransactionsOutsideRangeAreExcluded() {
        let before = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense,
            date: TestCalendar.date(2027, 2, 28, calendar: calendar), categoryID: UUID(), categoryName: "Groceries"
        )
        let after = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense,
            date: TestCalendar.date(2027, 4, 2, calendar: calendar), categoryID: UUID(), categoryName: "Groceries"
        )
        let result = calculator.breakdown(transactions: [before, after], kind: .expense, in: range)
        XCTAssertEqual(result.total, .zero)
        XCTAssertTrue(result.slices.isEmpty)
    }

    func testTransactionExactlyAtRangeStartIsIncluded() {
        let atStart = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: range.start, categoryID: UUID(), categoryName: "Groceries"
        )
        let result = calculator.breakdown(transactions: [atStart], kind: .expense, in: range)
        XCTAssertEqual(result.total, Money(minorUnits: 1_000))
    }

    func testTransactionExactlyAtRangeEndIsExcluded() {
        let atEnd = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: range.end, categoryID: UUID(), categoryName: "Groceries"
        )
        let result = calculator.breakdown(transactions: [atEnd], kind: .expense, in: range)
        XCTAssertEqual(result.total, .zero)
        XCTAssertTrue(result.slices.isEmpty)
    }

    // MARK: - Uncategorized slice

    func testNilCategoryTransactionsFormAnUncategorizedSliceIncludedInTotal() {
        let categorized = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Groceries"
        )
        let uncategorized = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 2_000), kind: .expense, date: midMonth, categoryID: nil
        )
        let result = calculator.breakdown(transactions: [categorized, uncategorized], kind: .expense, in: range)

        XCTAssertEqual(result.total, Money(minorUnits: 3_000))
        XCTAssertEqual(result.slices.count, 2)
        let uncategorizedSlice = result.slices.first { $0.categoryID == nil }
        XCTAssertEqual(uncategorizedSlice?.categoryName, "Uncategorized")
        XCTAssertEqual(uncategorizedSlice?.amount, Money(minorUnits: 2_000))
    }

    // MARK: - Deterministic tiebreak by name

    func testEqualAmountCategoriesTiebreakDeterministicallyByName() {
        let beta = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Beta"
        )
        let alpha = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: UUID(), categoryName: "Alpha"
        )
        // Deliberately passed in Beta-then-Alpha order so a pass here cannot
        // be explained by "input order happened to already be sorted".
        let result = calculator.breakdown(transactions: [beta, alpha], kind: .expense, in: range)
        XCTAssertEqual(result.slices.map { $0.categoryName }, ["Alpha", "Beta"])
    }
}
