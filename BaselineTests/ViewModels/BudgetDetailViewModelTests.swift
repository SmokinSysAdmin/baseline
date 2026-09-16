import XCTest
@testable import Baseline

/// Behavioural tests for ``BudgetDetailViewModel``.
///
/// No persistence stack and no services: this type reads snapshots and hands them to
/// `BudgetProgressCalculator`, so every scenario here is a hand-built array of
/// `BudgetSnapshot`/`TransactionSnapshot` values and a pinned `Calendar`.
///
/// Every expected figure below is derived by hand in minor units — `$250.00` is
/// `25_000`, spend is written out as the sum of the entries that produce it — so a
/// failure names a wrong number rather than sending the reader back to the
/// implementation to find out what the code would have said.
@MainActor
final class BudgetDetailViewModelTests: XCTestCase {

    // MARK: - Fixture identifiers

    private let budgetID = UUID()
    private let otherBudgetID = UUID()
    private let groceriesID = UUID()
    private let transportID = UUID()
    private let diningID = UUID()

    /// The month every report is computed for unless a test steps away from it.
    private let march = MonthKey(year: 2025, month: 3)

    /// UTC, so no test depends on a runner's time zone or on a DST transition.
    private let calendar = TestCalendar.utc

    // MARK: - Rows

    func testReportLinesBecomeRowsInSortIndexOrder() {
        let viewModel = makeViewModel()

        // Limits are declared groceries (2), transport (0), dining (1) below, so the
        // calculator's `sortIndex` ordering has to reverse that declaration order.
        XCTAssertEqual(
            viewModel.rows.map(\.line.categoryName),
            ["Transport", "Dining", "Groceries"]
        )
        XCTAssertEqual(viewModel.rows.map(\.id), [transportID, diningID, groceriesID])
    }

    func testTotalsAreTheSumOfEveryLine() {
        let viewModel = makeViewModel()

        // No explicit total limit on the budget, so the report falls back to the sum
        // of the per-category limits: 25_000 + 10_000 + 8_000.
        XCTAssertEqual(viewModel.report?.totalLimit, Money(minorUnits: 43_000))
        // Spend: groceries 8_420 + 1_580, transport 14_400, dining 6_800.
        XCTAssertEqual(viewModel.report?.totalSpent, Money(minorUnits: 31_200))
        XCTAssertEqual(viewModel.report?.totalRemaining, Money(minorUnits: 11_800))
        XCTAssertEqual(viewModel.displayCurrencyCode, "USD")
    }

    // MARK: - The overspent line

    func testAnOverspentLineKeepsItsNegativeRemainingUnclamped() throws {
        let viewModel = makeViewModel()
        let transport = try XCTUnwrap(viewModel.rows.first { $0.id == transportID }).line

        // Limit 10_000, spend 14_400, so the user is 4_400 minor units past it. The
        // whole point of the figure is to say how far over — a clamped `.zero` would
        // hide it, which is why `BudgetLine.remaining` is documented as unclamped.
        XCTAssertEqual(transport.limit, Money(minorUnits: 10_000))
        XCTAssertEqual(transport.spent, Money(minorUnits: 14_400))
        XCTAssertEqual(transport.remaining, Money(minorUnits: -4_400))
        XCTAssertTrue(transport.remaining.isNegative)
        XCTAssertEqual(transport.state, .over)
    }

    func testStatesLandOnTheExpectedBoundaries() throws {
        let viewModel = makeViewModel()

        let groceries = try XCTUnwrap(viewModel.rows.first { $0.id == groceriesID }).line
        // 10_000 of 25_000 is 0.4 — comfortably below the 0.80 near-limit threshold.
        XCTAssertEqual(groceries.fraction, 0.4, accuracy: 0.000_001)
        XCTAssertEqual(groceries.state, .under)

        let dining = try XCTUnwrap(viewModel.rows.first { $0.id == diningID }).line
        // 6_800 of 8_000 is exactly 0.85, at or above the threshold but not over.
        XCTAssertEqual(dining.fraction, 0.85, accuracy: 0.000_001)
        XCTAssertEqual(dining.state, .nearLimit)

        // The worst line wins for the header.
        XCTAssertEqual(viewModel.overallState, .over)
    }

    /// Pins the state-to-tone mapping the meters and figures are drawn with.
    ///
    /// Compared as `String(describing:)` rather than with `XCTAssertEqual` on the tone
    /// itself: `AmountTone` declares no `Equatable` conformance, and this test must not
    /// be the reason one is added to the design system.
    func testStateTonesMatchTheDesignIntent() {
        XCTAssertEqual(String(describing: BudgetStyle.tone(for: .under)), "neutral")
        XCTAssertEqual(String(describing: BudgetStyle.tone(for: .nearLimit)), "caution")
        XCTAssertEqual(String(describing: BudgetStyle.tone(for: .over)), "negative")
    }

    // MARK: - A month the budget does not cover

    func testAMonthOutsideTheBudgetIsInactiveRatherThanAScreenOfZeroes() {
        // A single-month budget: `repeatsMonthly` false, so only March is covered.
        let budget = SnapshotFixtures.makeBudget(
            id: budgetID,
            name: "March only",
            startMonth: march,
            repeatsMonthly: false,
            limits: [limit(categoryID: groceriesID, name: "Groceries", minorUnits: 25_000, sortIndex: 0)]
        )
        let viewModel = makeViewModel(
            budgets: [budget],
            transactions: [expense(8_420, categoryID: groceriesID, name: "Groceries", day: 5)]
        )

        XCTAssertFalse(viewModel.isInactiveThisMonth)
        XCTAssertEqual(viewModel.rows.count, 1)

        viewModel.showNextMonth()

        // April: the calculator returns no report at all, which must read as "not
        // running" and never as "ran and spent nothing".
        XCTAssertEqual(viewModel.month, MonthKey(year: 2025, month: 4))
        XCTAssertNil(viewModel.report)
        XCTAssertTrue(viewModel.isInactiveThisMonth)
        XCTAssertTrue(viewModel.rows.isEmpty)
        XCTAssertFalse(viewModel.isMissing)
        XCTAssertEqual(viewModel.overallFraction, 0)
        XCTAssertNil(viewModel.overlapNote)
    }

    func testADeletedBudgetIsMissingRatherThanInactive() {
        let viewModel = makeViewModel()

        // The row vanishes from the store while the screen is still open — an
        // ordinary race, since the screen only ever held an id.
        viewModel.replaceSnapshots(budgets: [], transactions: [], calendar: calendar)

        XCTAssertTrue(viewModel.isMissing)
        XCTAssertFalse(viewModel.isInactiveThisMonth)
        XCTAssertNil(viewModel.report)
        XCTAssertTrue(viewModel.rows.isEmpty)
        XCTAssertEqual(viewModel.budgetName, "Budget")
    }

    // MARK: - Month stepping

    func testSteppingTheMonthRecomputesEveryFigure() throws {
        let viewModel = makeViewModel(
            transactions: marchTransactions + [
                // February: one grocery entry of 5_000 and nothing else.
                expense(5_000, categoryID: groceriesID, name: "Groceries", month: 2, day: 14)
            ]
        )

        XCTAssertEqual(viewModel.report?.totalSpent, Money(minorUnits: 31_200))

        viewModel.showPreviousMonth()

        XCTAssertEqual(viewModel.month, MonthKey(year: 2025, month: 2))
        XCTAssertEqual(viewModel.report?.totalSpent, Money(minorUnits: 5_000))

        let groceries = try XCTUnwrap(viewModel.rows.first { $0.id == groceriesID }).line
        XCTAssertEqual(groceries.spent, Money(minorUnits: 5_000))
        XCTAssertEqual(groceries.remaining, Money(minorUnits: 20_000))
        XCTAssertEqual(groceries.state, .under)

        // February's transport line has no spend at all, so it is back under.
        let transport = try XCTUnwrap(viewModel.rows.first { $0.id == transportID }).line
        XCTAssertEqual(transport.spent, .zero)
        XCTAssertEqual(transport.remaining, Money(minorUnits: 10_000))
        XCTAssertEqual(transport.state, .under)

        viewModel.showNextMonth()

        XCTAssertEqual(viewModel.month, march)
        XCTAssertEqual(viewModel.report?.totalSpent, Money(minorUnits: 31_200))
    }

    // MARK: - Zero limits

    func testAZeroLimitLineProducesAFiniteFractionAndNoNaN() throws {
        let budget = SnapshotFixtures.makeBudget(
            id: budgetID,
            name: "No spend",
            startMonth: march,
            limits: [
                limit(categoryID: diningID, name: "Dining", minorUnits: 0, sortIndex: 0),
                limit(categoryID: transportID, name: "Transport", minorUnits: 0, sortIndex: 1)
            ]
        )
        let viewModel = makeViewModel(
            budgets: [budget],
            // Dining is untouched; transport has a single entry against a zero limit.
            transactions: [expense(2_500, categoryID: transportID, name: "Transport", day: 9)]
        )

        let dining = try XCTUnwrap(viewModel.rows.first { $0.id == diningID }).line
        XCTAssertTrue(dining.fraction.isFinite)
        XCTAssertEqual(dining.fraction, 0)
        XCTAssertEqual(dining.remaining, .zero)
        XCTAssertEqual(dining.state, .under)

        let transport = try XCTUnwrap(viewModel.rows.first { $0.id == transportID }).line
        // `Money.fraction(of:)` guards a zero total and returns exactly 0 rather than
        // dividing by zero, so an over-a-zero-limit line is `.over` with a finite
        // fraction — not an `infinity` or `NaN` that would break every meter.
        XCTAssertTrue(transport.fraction.isFinite)
        XCTAssertEqual(transport.fraction, 0)
        XCTAssertEqual(transport.remaining, Money(minorUnits: -2_500))
        XCTAssertEqual(transport.state, .over)

        // The header is derived from a zero total limit and must be just as finite.
        XCTAssertTrue(viewModel.overallFraction.isFinite)
        XCTAssertEqual(viewModel.overallFraction, 0)
        XCTAssertEqual(BudgetStyle.percentText(viewModel.overallFraction), "0%")
    }

    // MARK: - Overlapping budgets

    func testASharedCategoryIsNotedAndItsSpendIsNotSplit() throws {
        let other = SnapshotFixtures.makeBudget(
            id: otherBudgetID,
            name: "Eating out",
            startMonth: march,
            limits: [limit(categoryID: diningID, name: "Dining", minorUnits: 4_000, sortIndex: 0)]
        )
        let viewModel = makeViewModel(budgets: [primaryBudget, other])

        let dining = try XCTUnwrap(viewModel.rows.first { $0.id == diningID })
        XCTAssertTrue(dining.isSharedWithAnotherBudget)
        // Unchanged by the overlap: a budget is a view over the shared ledger, so the
        // entry counts in full here *and* in "Eating out". Nothing is deduplicated.
        XCTAssertEqual(dining.line.spent, Money(minorUnits: 6_800))

        let groceries = try XCTUnwrap(viewModel.rows.first { $0.id == groceriesID })
        XCTAssertFalse(groceries.isSharedWithAnotherBudget)

        XCTAssertEqual(viewModel.overlaps.map(\.categoryName), ["Dining"])
        XCTAssertEqual(viewModel.overlaps.first?.otherBudgetNames, ["Eating out"])

        let note = try XCTUnwrap(viewModel.overlapNote)
        XCTAssertTrue(note.contains("Dining"))
        XCTAssertTrue(note.contains("Eating out"))
        XCTAssertTrue(note.contains("nothing is charged twice"))
    }

    func testAPausedOtherBudgetProducesNoOverlapNote() {
        let paused = SnapshotFixtures.makeBudget(
            id: otherBudgetID,
            name: "Eating out",
            startMonth: march,
            isActive: false,
            limits: [limit(categoryID: diningID, name: "Dining", minorUnits: 4_000, sortIndex: 0)]
        )
        let viewModel = makeViewModel(budgets: [primaryBudget, paused])

        XCTAssertTrue(viewModel.overlaps.isEmpty)
        XCTAssertNil(viewModel.overlapNote)
    }

    // MARK: - Fixtures

    /// Three limits, declared out of `sortIndex` order on purpose so the ordering
    /// assertion above cannot pass by accident.
    private var primaryBudget: BudgetSnapshot {
        SnapshotFixtures.makeBudget(
            id: budgetID,
            name: "Monthly essentials",
            startMonth: MonthKey(year: 2025, month: 1),
            limits: [
                limit(categoryID: groceriesID, name: "Groceries", minorUnits: 25_000, sortIndex: 2),
                limit(categoryID: transportID, name: "Transport", minorUnits: 10_000, sortIndex: 0),
                limit(categoryID: diningID, name: "Dining", minorUnits: 8_000, sortIndex: 1)
            ]
        )
    }

    /// March 2025: groceries 8_420 + 1_580, transport 14_400, dining 6_800.
    private var marchTransactions: [TransactionSnapshot] {
        [
            expense(8_420, categoryID: groceriesID, name: "Groceries", day: 3),
            expense(1_580, categoryID: groceriesID, name: "Groceries", day: 18),
            expense(14_400, categoryID: transportID, name: "Transport", day: 6),
            expense(6_800, categoryID: diningID, name: "Dining", day: 21)
        ]
    }

    private func makeViewModel(
        budgets: [BudgetSnapshot]? = nil,
        transactions: [TransactionSnapshot]? = nil
    ) -> BudgetDetailViewModel {
        let viewModel = BudgetDetailViewModel(budgetID: budgetID, month: march, calendar: calendar)
        viewModel.replaceSnapshots(
            budgets: budgets ?? [primaryBudget],
            transactions: transactions ?? marchTransactions,
            calendar: calendar
        )
        return viewModel
    }

    private func limit(
        categoryID: UUID,
        name: String,
        minorUnits: Int,
        sortIndex: Int
    ) -> BudgetLimitSnapshot {
        SnapshotFixtures.makeBudgetLimit(
            limit: Money(minorUnits: minorUnits),
            categoryID: categoryID,
            categoryName: name,
            sortIndex: sortIndex
        )
    }

    private func expense(
        _ minorUnits: Int,
        categoryID: UUID,
        name: String,
        month: Int = 3,
        day: Int
    ) -> TransactionSnapshot {
        SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: minorUnits),
            kind: .expense,
            date: TestCalendar.date(2025, month, day),
            categoryID: categoryID,
            categoryName: name
        )
    }
}
