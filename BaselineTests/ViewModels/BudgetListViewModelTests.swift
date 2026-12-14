import XCTest
@testable import Baseline

/// Which list each budget lands in on the budgets tab: this month's cards, the
/// "doesn't apply to this month" note, or Paused.
@MainActor
final class BudgetListViewModelTests: XCTestCase {

    private let march = MonthKey(year: 2025, month: 3)
    private let calendar = TestCalendar.utc

    func testAPausedBudgetIsListedAsPausedAndNowhereElse() {
        let viewModel = makeViewModel([
            BudgetSnapshot(name: "Groceries", startMonth: march),
            BudgetSnapshot(name: "Holiday", startMonth: march, isActive: false),
        ])

        XCTAssertEqual(viewModel.entries.map(\.report.budgetName), ["Groceries"])
        XCTAssertEqual(viewModel.pausedBudgets.map(\.name), ["Holiday"])
        XCTAssertTrue(viewModel.dormantBudgets.isEmpty)
    }

    func testABudgetOutsideThisMonthIsDormantNotPaused() {
        let viewModel = makeViewModel([
            BudgetSnapshot(name: "Groceries", startMonth: march),
            BudgetSnapshot(name: "Next year", startMonth: MonthKey(year: 2026, month: 1)),
        ])

        XCTAssertEqual(viewModel.dormantBudgets.map(\.name), ["Next year"])
        XCTAssertTrue(viewModel.pausedBudgets.isEmpty)
    }

    func testWhenEveryBudgetIsPausedTheScreenDoesNotSayToStepTheMonth() {
        let viewModel = makeViewModel([
            BudgetSnapshot(name: "Rent", startMonth: march, isActive: false),
            BudgetSnapshot(name: "Groceries", startMonth: march, isActive: false),
        ])

        XCTAssertFalse(viewModel.hasNoBudgets)
        XCTAssertFalse(viewModel.hasNoneThisMonth)
        XCTAssertEqual(viewModel.pausedBudgets.map(\.name), ["Groceries", "Rent"])
    }

    func testRunningBudgetsOutsideThisMonthStillAskToStepTheMonth() {
        let viewModel = makeViewModel([
            BudgetSnapshot(name: "Next year", startMonth: MonthKey(year: 2026, month: 1)),
            BudgetSnapshot(name: "Paused", startMonth: march, isActive: false),
        ])

        XCTAssertTrue(viewModel.hasNoneThisMonth)
        XCTAssertEqual(viewModel.runningBudgets.map(\.name), ["Next year"])
    }

    private func makeViewModel(_ budgets: [BudgetSnapshot]) -> BudgetListViewModel {
        let viewModel = BudgetListViewModel(
            referenceDate: TestCalendar.date(2025, 3, 15, hour: 12),
            calendar: calendar
        )
        viewModel.replaceSnapshots(budgets: budgets, transactions: [], calendar: calendar)
        return viewModel
    }
}
