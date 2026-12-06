import XCTest
@testable import Baseline

/// Every remaining/fraction/state value below is hand-computed from the
/// fixture minor-unit amounts and cross-checked with Python (plain integer
/// subtraction and division -- e.g. `62500/50000 == 1.25`,
/// `8000/10000 == 0.80`), never derived by running
/// `BudgetProgressCalculator` itself. See `BudgetRecurrenceWindowTests` for
/// the separate, dedicated suite covering "is this budget active in this
/// month" (`BudgetSnapshot.isActive(in:)`); this file assumes an active
/// budget throughout except for one smoke test.
final class BudgetProgressCalculatorTests: XCTestCase {
    private let calculator = BudgetProgressCalculator()
    private let calendar = TestCalendar.utc
    private let month = MonthKey(year: 2027, month: 3)

    private var midMonth: Date { TestCalendar.date(2027, 3, 15, calendar: calendar) }

    // MARK: - Not active in month

    func testInactiveBudgetProducesNoReport() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, isActive: false, limits: [limit])
        let result = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)
        XCTAssertNil(result)
    }

    // MARK: - Single category, no transactions

    func testSingleCategoryWithNoTransactionsHasZeroSpendAndFullRemaining() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 50_000), categoryID: categoryID, categoryName: "Groceries"
        )
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])

        let report = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)

        XCTAssertEqual(report?.lines.count, 1)
        let line = report?.lines[0]
        XCTAssertEqual(line?.spent, .zero)
        XCTAssertEqual(line?.remaining, Money(minorUnits: 50_000))
        XCTAssertEqual(line?.fraction, 0.0)
        XCTAssertEqual(line?.state, .under)
    }

    // MARK: - Under limit

    func testSingleCategoryUnderLimit() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 20_000), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        // 20000/50000 == 0.4 (Python-verified).
        XCTAssertEqual(line?.spent, Money(minorUnits: 20_000))
        XCTAssertEqual(line?.remaining, Money(minorUnits: 30_000))
        XCTAssertEqual(line?.fraction, 0.4)
        XCTAssertEqual(line?.state, .under)
    }

    // MARK: - Exactly at limit -- the critical boundary

    /// Landing exactly on the limit is `.nearLimit`, **not** `.over`. `.over`
    /// requires strictly exceeding the limit; see `BudgetLineState`'s doc
    /// comment. This is the single most likely off-by-one in the whole
    /// calculator, so it gets its own dedicated test rather than being
    /// folded into a table of other cases.
    func testSpendingExactlyAtLimitIsNearLimitNotOver() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 50_000), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        XCTAssertEqual(line?.remaining, .zero)
        XCTAssertEqual(line?.fraction, 1.0)
        XCTAssertEqual(line?.state, .nearLimit, "spent == limit must be .nearLimit, not .over")
    }

    // MARK: - Over limit: remaining goes negative, not clamped

    func testOverLimitRemainingGoesNegativeNotClamped() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 62_500), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        // 62500/50000 == 1.25; 50000 - 62500 == -12500 (Python-verified).
        XCTAssertEqual(line?.remaining, Money(minorUnits: -12_500))
        XCTAssertEqual(line?.fraction, 1.25)
        XCTAssertEqual(line?.state, .over)
    }

    // MARK: - nearLimit threshold, both sides pinned

    func testFractionExactlyAtNearLimitThresholdIsNearLimit() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 10_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 8_000), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        // 8000/10000 == 0.80 exactly (Python-verified).
        XCTAssertEqual(line?.fraction, 0.80)
        XCTAssertEqual(line?.state, .nearLimit)
    }

    func testFractionOneCentUnderThresholdIsUnder() throws {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 10_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 7_999), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        // 7999/10000 == 0.7999 (Python-verified), just under 0.80.
        XCTAssertEqual(try XCTUnwrap(line?.fraction), 0.7999, accuracy: 0.00001)
        XCTAssertEqual(line?.state, .under)
    }

    // MARK: - Zero-limit line: fraction is 0, not NaN; any spend is .over

    func testZeroLimitLineHasZeroFractionNotNaNAndIsOverOnAnySpend() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: .zero, categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        let line = report?.lines[0]

        XCTAssertEqual(line?.fraction, 0.0)
        XCTAssertFalse(line?.fraction.isNaN ?? true)
        XCTAssertEqual(line?.remaining, Money(minorUnits: -1_000))
        XCTAssertEqual(line?.state, .over)
    }

    // MARK: - Income is never counted toward an expense budget

    func testIncomeInALimitedCategoryDoesNotCountAsSpend() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 20_000), kind: .income, date: midMonth, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [income], calendar: calendar)
        let line = report?.lines[0]

        XCTAssertEqual(line?.spent, .zero, "income must never increase a budget line's spend")
        XCTAssertEqual(line?.remaining, Money(minorUnits: 50_000))
    }

    // MARK: - Month boundary filtering, half-open

    func testTransactionsOutsideMonthAreExcluded() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let before = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense,
            date: TestCalendar.date(2027, 2, 28, calendar: calendar), categoryID: categoryID
        )
        let after = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense,
            date: TestCalendar.date(2027, 4, 2, calendar: calendar), categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [before, after], calendar: calendar)
        XCTAssertEqual(report?.lines[0].spent, .zero)
    }

    func testTransactionAtFirstInstantOfMonthIsIncluded() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let firstInstant = TestCalendar.date(2027, 3, 1, calendar: calendar)
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: firstInstant, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        XCTAssertEqual(report?.lines[0].spent, Money(minorUnits: 1_000))
    }

    func testTransactionAtFirstInstantOfNextMonthIsExcluded() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let nextMonthFirstInstant = TestCalendar.date(2027, 4, 1, calendar: calendar)
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: nextMonthFirstInstant, categoryID: categoryID
        )

        let report = calculator.report(for: budget, month: month, transactions: [transaction], calendar: calendar)
        XCTAssertEqual(report?.lines[0].spent, .zero)
    }

    // MARK: - Orphaned limit (categoryID == nil) produces no line

    func testOrphanedLimitProducesNoLineAndDoesNotContributeToTotalLimit() {
        let orphaned = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 5_000), categoryID: nil, categoryName: "Deleted Category"
        )
        let validCategoryID = UUID()
        let valid = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 3_000), categoryID: validCategoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [orphaned, valid])

        let report = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)

        XCTAssertEqual(report?.lines.count, 1)
        XCTAssertFalse(report?.lines.contains { $0.categoryName == "Deleted Category" } ?? true)
        XCTAssertEqual(report?.totalLimit, Money(minorUnits: 3_000))
    }

    // MARK: - Expenses in an unlimited category are ignored entirely

    func testExpensesInAnUnlimitedCategoryDoNotAffectTotalSpent() {
        let limitedCategoryID = UUID()
        let unlimitedCategoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: limitedCategoryID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limit])
        let limitedExpense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: limitedCategoryID
        )
        let unlimitedExpense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 9_999), kind: .expense, date: midMonth, categoryID: unlimitedCategoryID
        )

        let report = calculator.report(
            for: budget, month: month, transactions: [limitedExpense, unlimitedExpense], calendar: calendar
        )

        XCTAssertEqual(report?.lines.count, 1)
        XCTAssertEqual(report?.totalSpent, Money(minorUnits: 1_000))
    }

    // MARK: - Multiple categories: per-line numbers, totals

    func testMultipleCategoriesProduceCorrectPerLineAndAggregateTotals() {
        let groceriesID = UUID()
        let funID = UUID()
        let rentID = UUID()
        let groceries = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 50_000), categoryID: groceriesID, categoryName: "Groceries"
        )
        let fun = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 10_000), categoryID: funID, categoryName: "Fun"
        )
        let rent = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 100_000), categoryID: rentID, categoryName: "Rent"
        )
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [groceries, fun, rent])

        let transactions = [
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 20_000), kind: .expense, date: midMonth, categoryID: groceriesID
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 10_000), kind: .expense, date: midMonth, categoryID: funID
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 120_000), kind: .expense, date: midMonth, categoryID: rentID
            ),
        ]

        let report = calculator.report(for: budget, month: month, transactions: transactions, calendar: calendar)

        // Python-verified: totalLimit 160000, totalSpent 150000, totalRemaining 10000.
        XCTAssertEqual(report?.totalLimit, Money(minorUnits: 160_000))
        XCTAssertEqual(report?.totalSpent, Money(minorUnits: 150_000))
        XCTAssertEqual(report?.totalRemaining, Money(minorUnits: 10_000))

        let byName = Dictionary(uniqueKeysWithValues: (report?.lines ?? []).map { ($0.categoryName, $0) })
        XCTAssertEqual(byName["Groceries"]?.remaining, Money(minorUnits: 30_000))
        XCTAssertEqual(byName["Groceries"]?.state, .under)
        XCTAssertEqual(byName["Fun"]?.remaining, .zero)
        XCTAssertEqual(byName["Fun"]?.state, .nearLimit)
        XCTAssertEqual(byName["Rent"]?.remaining, Money(minorUnits: -20_000))
        XCTAssertEqual(byName["Rent"]?.state, .over)
    }

    // MARK: - Explicit totalLimit overrides the summed per-category total

    func testExplicitTotalLimitOverridesSummedPerCategoryTotal() {
        let categoryID = UUID()
        let limit = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let budget = SnapshotFixtures.makeBudget(
            startMonth: month, totalLimit: Money(minorUnits: 1_000_000), limits: [limit]
        )

        let report = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)

        XCTAssertEqual(report?.totalLimit, Money(minorUnits: 1_000_000))
    }

    // MARK: - totalRemaining is nil when totalLimit is nil

    func testTotalRemainingIsNilWhenTotalLimitIsNil() {
        // No explicit `totalLimit` and no per-category limits at all: there
        // is nothing to sum, so `totalLimit` (and therefore
        // `totalRemaining`) is nil rather than a misleading `.zero`.
        let budget = SnapshotFixtures.makeBudget(startMonth: month, totalLimit: nil, limits: [])

        let report = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)

        XCTAssertNil(report?.totalLimit)
        XCTAssertNil(report?.totalRemaining)
    }

    // MARK: - Lines ordered by sortIndex, name tiebreak

    func testLinesAreOrderedBySortIndexThenNameTiebreak() {
        let zeta = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 1_000), categoryID: UUID(), categoryName: "Zeta", sortIndex: 2
        )
        let beta = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 1_000), categoryID: UUID(), categoryName: "Beta", sortIndex: 0
        )
        let alpha = SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: 1_000), categoryID: UUID(), categoryName: "Alpha", sortIndex: 0
        )
        // Deliberately passed in an order that is neither sortIndex order
        // nor name order, so a pass here cannot be explained by "input
        // order happened to already be sorted".
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [zeta, alpha, beta])

        let report = calculator.report(for: budget, month: month, transactions: [], calendar: calendar)

        XCTAssertEqual(report?.lines.map { $0.categoryName }, ["Alpha", "Beta", "Zeta"])
    }

    // MARK: - overallState: over / nearLimit / under

    func testOverallStateIsOverWhenAnyLineIsOver() {
        let groceriesID = UUID()
        let funID = UUID()
        let groceries = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: groceriesID)
        let fun = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 10_000), categoryID: funID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [groceries, fun])
        let transactions = [
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 62_500), kind: .expense, date: midMonth, categoryID: groceriesID
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 2_000), kind: .expense, date: midMonth, categoryID: funID
            ),
        ]

        let report = calculator.report(for: budget, month: month, transactions: transactions, calendar: calendar)
        XCTAssertEqual(report?.overallState, .over)
    }

    func testOverallStateIsNearLimitWhenAnyLineIsNearAndNoneAreOver() {
        let rentID = UUID()
        let funID = UUID()
        let rent = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 20_000), categoryID: rentID)
        let fun = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 10_000), categoryID: funID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [rent, fun])
        let transactions = [
            // 18000/20000 == 0.9 (Python-verified) -> nearLimit.
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 18_000), kind: .expense, date: midMonth, categoryID: rentID
            ),
            // 1000/10000 == 0.1 -> under.
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: funID
            ),
        ]

        let report = calculator.report(for: budget, month: month, transactions: transactions, calendar: calendar)
        XCTAssertEqual(report?.overallState, .nearLimit)
    }

    func testOverallStateIsUnderWhenAllLinesAreUnder() {
        let categoryAID = UUID()
        let categoryBID = UUID()
        let limitA = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 10_000), categoryID: categoryAID)
        let limitB = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 20_000), categoryID: categoryBID)
        let budget = SnapshotFixtures.makeBudget(startMonth: month, limits: [limitA, limitB])
        let transactions = [
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 1_000), kind: .expense, date: midMonth, categoryID: categoryAID
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 5_000), kind: .expense, date: midMonth, categoryID: categoryBID
            ),
        ]

        let report = calculator.report(for: budget, month: month, transactions: transactions, calendar: calendar)
        XCTAssertEqual(report?.overallState, .under)
    }

    // MARK: - Overlapping budgets: independent by design

    /// Two active budgets both put a limit on the same category in the same
    /// month. `BudgetProgressCalculator.counts(transaction:towardBudget:month:calendar:)`
    /// documents this as deliberate: budgets are independent views over the
    /// shared ledger in Phase 1, not mutually exclusive claims, so the same
    /// transaction counts fully toward both. Pinning this here makes the
    /// decision visible; to change to mutually-exclusive budgets, that one
    /// function (and only that function) needs a tie-break rule and would
    /// need this test updated to match the new policy.
    func testOverlappingBudgetsEachCountTheSameTransaction_IndependentByDesign() {
        let categoryID = UUID()
        let limitA = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 50_000), categoryID: categoryID)
        let limitB = SnapshotFixtures.makeBudgetLimit(limit: Money(minorUnits: 30_000), categoryID: categoryID)
        let budgetA = SnapshotFixtures.makeBudget(name: "Budget A", startMonth: month, limits: [limitA])
        let budgetB = SnapshotFixtures.makeBudget(name: "Budget B", startMonth: month, limits: [limitB])
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 10_000), kind: .expense, date: midMonth, categoryID: categoryID
        )

        let reportA = calculator.report(for: budgetA, month: month, transactions: [transaction], calendar: calendar)
        let reportB = calculator.report(for: budgetB, month: month, transactions: [transaction], calendar: calendar)

        XCTAssertEqual(reportA?.totalSpent, Money(minorUnits: 10_000))
        XCTAssertEqual(reportB?.totalSpent, Money(minorUnits: 10_000))
    }
}
