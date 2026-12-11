import Foundation
import Observation

/// One budget's progress for the month on screen, wrapped so a `ForEach` can
/// identify it.
///
/// `BudgetReport` is a plain `Equatable` value and deliberately not
/// `Identifiable` — it is a calculation result, and identity belongs to the budget
/// it was computed for. This wrapper supplies that identity without teaching the
/// domain layer about SwiftUI's list requirements.
struct BudgetMonthEntry: Identifiable, Equatable {

    /// The report as the calculator produced it, unmodified.
    let report: BudgetReport

    var id: UUID { report.budgetID }
}

/// The budgets screen's state: which month is on screen, and every budget that
/// applies to it with its progress already computed.
///
/// ## What it owns and what it does not
/// Derivation, not fetching — the same split `AccountListViewModel` documents.
/// Budgets and the ledger arrive from the view's `@Query` through
/// ``replaceSnapshots(budgets:transactions:calendar:)``, so a saved edit reaches
/// this screen because SwiftData re-ran the query, not because anything here
/// remembered to re-fetch.
///
/// ## Why the month is navigation state and the calendar is not
/// ``month`` is moved only by the user, through ``showPreviousMonth()`` and
/// ``showNextMonth()``. ``replaceSnapshots(budgets:transactions:calendar:)``
/// refreshes the calendar every pass — a user can cross a time zone while the app
/// is open, and month boundaries are computed in whatever calendar the environment
/// currently resolves — but it never touches the month itself. Re-deriving the
/// month from "now" on each pass would silently drag the screen back to today
/// while somebody was reading last March.
@Observable
@MainActor
final class BudgetListViewModel {

    /// Every budget the user has switched on or off, as the store ordered them.
    private(set) var budgets: [BudgetSnapshot] = []

    /// The whole ledger. `BudgetProgressCalculator` needs it to count spend, and
    /// it does the month filtering itself, so there is nothing to narrow here.
    private(set) var transactions: [TransactionSnapshot] = []

    /// The month every report on screen is computed for.
    private(set) var month: MonthKey

    /// Text for an ``ErrorBanner``, or `nil`. Nothing on this screen is fatal: a
    /// failed switch-off leaves the budget exactly as it was.
    private(set) var errorMessage: String?

    private let calculator = BudgetProgressCalculator()
    private var calendar: Calendar

    /// - Parameters:
    ///   - referenceDate: What "this month" means when the screen opens. Defaulted
    ///     so the view can declare `@State private var viewModel =
    ///     BudgetListViewModel()` — a `@State` initializer cannot read the
    ///     environment — and injectable so a test or preview never depends on the
    ///     day it runs.
    ///   - calendar: Used once, to resolve `referenceDate` into a month. Replaced
    ///     on the first `replaceSnapshots` call by the environment's own.
    init(referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        self.month = MonthKey(date: referenceDate, calendar: calendar)
    }

    // MARK: - Derived state

    /// Every budget that applies to ``month``, each with its progress report.
    ///
    /// `compactMap` rather than `map`: `report(for:month:transactions:calendar:)`
    /// returns `nil` for a budget that does not cover the month, and the filter
    /// above already excludes those — so the `nil` branch is unreachable in
    /// practice and dropping it is the only correct thing to do if it ever is
    /// reached. A zeroed placeholder would read as "this budget spent nothing",
    /// which is exactly the lie the calculator returns `nil` to prevent.
    var entries: [BudgetMonthEntry] {
        budgets
            .filter { $0.isActive(in: month) }
            .compactMap { budget in
                calculator.report(
                    for: budget,
                    month: month,
                    transactions: transactions,
                    calendar: calendar
                )
            }
            .map(BudgetMonthEntry.init(report:))
    }

    /// `true` when the user has never created a budget — the first-run state.
    var hasNoBudgets: Bool { budgets.isEmpty }

    /// `true` when budgets are switched on but none of them covers the month on
    /// screen. A different message from ``hasNoBudgets``: the answer is to step
    /// the month, not to create anything. Paused budgets don't count: they are
    /// listed on their own, with a way to resume them.
    var hasNoneThisMonth: Bool { !runningBudgets.isEmpty && entries.isEmpty }

    /// Budgets that are switched on, whatever months they cover.
    var runningBudgets: [BudgetSnapshot] {
        budgets.filter(\.isActive)
    }

    /// Budgets that are switched on but do not apply to this month, so the screen
    /// can say so instead of leaving the user wondering where one went.
    var dormantBudgets: [BudgetSnapshot] {
        runningBudgets.filter { !$0.isActive(in: month) }
    }

    /// Budgets the user has paused, by name. They apply to no month until resumed.
    var pausedBudgets: [BudgetSnapshot] {
        budgets.filter { !$0.isActive }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The currency every figure on this screen is printed in.
    ///
    /// Taken from the ledger rather than from a preference, because Phase 1 has no
    /// exchange rate: a budget's limit and the spend counted against it are only
    /// comparable while they are the same currency, and the ledger is where that
    /// currency is actually recorded. `"USD"` is the fallback for an empty store,
    /// where no figure has anything to print anyway.
    var displayCurrencyCode: String {
        transactions.first?.currencyCode ?? "USD"
    }

    // MARK: - Month navigation

    func showPreviousMonth() { month = month.previous }

    func showNextMonth() { month = month.next }

    // MARK: - Input

    /// Replaces the budgets, the ledger they are measured against, and the
    /// calendar month boundaries are computed in.
    ///
    /// Cheap and idempotent: assigning equal values changes nothing an observer can
    /// see, so this is safe to call on every body pass.
    func replaceSnapshots(
        budgets: [BudgetSnapshot],
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) {
        self.budgets = budgets
        self.transactions = transactions
        self.calendar = calendar
    }

    // MARK: - Actions

    /// Pauses or resumes a budget without deleting it.
    ///
    /// Note which question this answers: `isActive` means "the user has this
    /// budget switched on", which is not the same as "it applies to the month on
    /// screen" — that one is `BudgetSnapshot.isActive(in:)`. Pausing a budget
    /// removes it from every month at once.
    func setActive(_ id: UUID, isActive: Bool, using service: BudgetService) async {
        await perform(fallback: "Couldn't change that budget. Please try again.") {
            try await service.setActive(id, isActive: isActive)
        }
    }

    /// Deletes a budget and its limits.
    ///
    /// No confirmation is demanded here because nothing about a person's spending
    /// is destroyed: a budget is a plan laid over the ledger, and every transaction
    /// it was measuring survives it untouched. The list offers this behind a
    /// non-full swipe so it cannot be triggered by a flick.
    func delete(_ id: UUID, using service: BudgetService) async {
        await perform(fallback: "Couldn't delete that budget. Please try again.") {
            try await service.delete(id)
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// Runs a write and routes its failure to the banner, clearing the banner on
    /// success so a fixed problem stops being reported.
    private func perform(fallback: String, _ work: () async throws -> Void) async {
        do {
            try await work()
            errorMessage = nil
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = fallback
            }
        }
    }
}
