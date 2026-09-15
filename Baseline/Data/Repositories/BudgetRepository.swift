import Foundation

/// Read access to budgets and their per-category limits, expressed only in
/// domain value types.
///
/// See `TransactionRepository` for why this layer exists, why it returns
/// snapshots, and why it is `@MainActor`.
///
/// ## What `active()` means — and what it does not
/// `active()` means "the user has not switched this budget off", i.e. the stored
/// `isActive` flag. It does **not** mean "applies to the month on screen". That
/// second question depends on `repeatsMonthly` plus a start/end month
/// comparison, and it is answered by `BudgetSnapshot.isActive(in:)` in the
/// domain layer, exactly as `RecordPredicates.activeBudgets()` documents.
///
/// The split matters because the two answers differ for a real user: a budget
/// switched on but scoped to last quarter is `active()` and not
/// `isActive(in: thisMonth)`. Encoding the month comparison down here would mean
/// re-deriving month arithmetic inside a query expression, which
/// `RecordPredicates` forbids for good reason — so the pattern is always
/// `active()` followed by `filter { $0.isActive(in: month) }`.
///
/// ## Limits come back with the budget, not separately
/// Every `BudgetSnapshot` returned here already carries its
/// `[BudgetLimitSnapshot]`, each one denormalized with its category's name, glyph
/// and colour. There is deliberately no `limits(forBudget:)` method: a budget is
/// never useful without its limits — the progress report is computed from them —
/// so a second round trip would be paid on every single read, and a call site
/// that forgot to make it would silently render a budget with no spending at all.
/// Reading them eagerly is also what lets `BudgetProgressCalculator` be a pure
/// function over values.
@MainActor
protocol BudgetRepository {

    /// Every budget, switched-off ones included, newest first.
    ///
    /// Needed by the budgets management screen, which has to show a disabled
    /// budget in order to let the user switch it back on.
    func all() throws -> [BudgetSnapshot]

    /// Budgets the user has switched on, newest first. Narrow to a month with
    /// `BudgetSnapshot.isActive(in:)`.
    func active() throws -> [BudgetSnapshot]

    /// The budget with this identity, or `nil` if it has been deleted.
    func byID(_ id: UUID) throws -> BudgetSnapshot?
}
