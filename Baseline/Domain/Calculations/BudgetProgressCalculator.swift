import Foundation

/// Computes a `BudgetReport` -- limit vs. actual spend, per category and in
/// aggregate -- for one budget in one month.
///
/// This is the highest-stakes calculation in the app: it is the number a
/// user reads to decide whether they can afford to spend more this month.
/// Every derived value here is intentionally simple, exact integer `Money`
/// arithmetic (see `Money`'s doc comment on why `Double` is never used for
/// money), with the classification boundaries pinned explicitly in
/// `BudgetProgressCalculatorTests` rather than left to be "whatever the code
/// happens to do".
struct BudgetProgressCalculator: Sendable {
    /// The fraction of a limit at or above which a line is considered
    /// "near" it (but not yet over). `0.80` means 80% spent. Exposed as a
    /// constant, not hardcoded at each call site, so a future design change
    /// (e.g. a user-configurable warning threshold) only has to change this
    /// one value.
    static let nearLimitThreshold: Double = 0.80

    init() {}

    /// Builds this budget's progress report for `month`, or `nil` if the
    /// budget does not apply to `month` at all.
    ///
    /// ## Why `nil` rather than a zeroed-out report
    /// Returning a report with every field at zero for a month the budget
    /// does not cover would look, to any caller that forgets to check
    /// `isActive(in:)` itself, exactly like "this budget genuinely has zero
    /// spend this month" -- a silent lie. `nil` forces every call site to
    /// handle "not applicable" as a distinct case from "applicable, all
    /// zero".
    func report(
        for budget: BudgetSnapshot,
        month: MonthKey,
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) -> BudgetReport? {
        guard budget.isActive(in: month) else { return nil }

        let countedExpenses = transactions.filter {
            Self.counts(transaction: $0, towardBudget: budget, month: month, calendar: calendar)
        }
        let expensesByCategory = Dictionary(grouping: countedExpenses, by: { $0.categoryID })

        // Orphaned limits (categoryID == nil) are dropped entirely, before
        // sorting or totaling: a limit with no category left to spend
        // against cannot produce a line the user could ever satisfy, and
        // including it in `totalLimit` would inflate the aggregate cap with
        // an amount nothing can ever count against. See
        // `BudgetLimitSnapshot`'s doc comment for why orphaning happens at
        // all instead of cascading the delete.
        let validLimits = budget.limits
            .filter { $0.categoryID != nil }
            .sorted(by: Self.limitOrdering)

        let lines = validLimits.compactMap { limitSnapshot -> BudgetLine? in
            guard let categoryID = limitSnapshot.categoryID else { return nil }
            let spent = Money.sum((expensesByCategory[categoryID] ?? []).map { $0.amount })
            return Self.line(for: limitSnapshot, categoryID: categoryID, spent: spent)
        }

        let totalSpent = Money.sum(lines.map { $0.spent })
        let totalLimit = budget.totalLimit ?? (validLimits.isEmpty ? nil : Money.sum(validLimits.map { $0.limit }))
        let totalRemaining = totalLimit.map { $0 - totalSpent }

        return BudgetReport(
            budgetID: budget.id,
            budgetName: budget.name,
            month: month,
            totalLimit: totalLimit,
            totalSpent: totalSpent,
            totalRemaining: totalRemaining,
            lines: lines
        )
    }

    /// Whether `transaction` counts toward `budget`'s spend for `month`.
    ///
    /// A transaction counts when it is an **expense** (income never counts
    /// against an expense budget -- there is no "budget" concept for money
    /// arriving) and its `date` falls within `month`'s half-open interval.
    /// Category matching against the budget's limits happens separately, in
    /// `report(for:month:transactions:calendar:)`, because "does this
    /// transaction count toward the budget's period at all" and "which line
    /// does it land on" are different questions.
    ///
    /// ## Overlapping-budget policy -- isolated here on purpose
    /// This app allows multiple simultaneous, independent budgets. If two
    /// active budgets both put a limit on, say, "Groceries" in the same
    /// month, a single grocery transaction counts fully toward **both**
    /// budgets' spend. That is the deliberate Phase 1 behavior: a budget is
    /// an independent *view* over the shared ledger, not a claim that
    /// removes a transaction from other views. This function is the single
    /// place that policy lives, precisely so it can be changed later without
    /// hunting through the rest of the calculator: this function does not
    /// even inspect other budgets, only `budget` and `month`, so making
    /// budgets mutually exclusive instead would require passing in the full
    /// set of active budgets *and* deciding a tie-break rule for which one
    /// claims a transaction that falls under several at once (first by
    /// creation date? by an explicit priority field? smallest remaining
    /// limit first?) -- a decision this codebase has not made and does not
    /// need to make while every call site can keep treating budgets as
    /// independent.
    static func counts(
        transaction: TransactionSnapshot,
        towardBudget budget: BudgetSnapshot,
        month: MonthKey,
        calendar: Calendar
    ) -> Bool {
        transaction.kind == .expense && month.contains(transaction.date, calendar: calendar)
    }

    /// Orders `BudgetLimitSnapshot`s by `sortIndex` ascending, then by
    /// `categoryName` ascending when two limits share a `sortIndex` -- the
    /// same deterministic-tiebreak pattern `CategoryBreakdownCalculator`
    /// uses, so two limits created with the same manual position never
    /// silently reshuffle between renders.
    private static func limitOrdering(_ lhs: BudgetLimitSnapshot, _ rhs: BudgetLimitSnapshot) -> Bool {
        if lhs.sortIndex != rhs.sortIndex {
            return lhs.sortIndex < rhs.sortIndex
        }
        return lhs.categoryName < rhs.categoryName
    }

    /// Builds one `BudgetLine` from a valid (non-orphaned) limit and its
    /// already-computed `spent` total.
    private static func line(for limitSnapshot: BudgetLimitSnapshot, categoryID: UUID, spent: Money) -> BudgetLine {
        let limit = limitSnapshot.limit
        return BudgetLine(
            categoryID: categoryID,
            categoryName: limitSnapshot.categoryName,
            symbolName: limitSnapshot.categorySymbolName,
            colorHex: limitSnapshot.categoryColorHex,
            limit: limit,
            spent: spent,
            remaining: limit - spent,
            fraction: spent.fraction(of: limit),
            state: state(spent: spent, limit: limit)
        )
    }

    /// Classifies one line's spend against its limit.
    ///
    /// ## The critical boundary
    /// `.over` requires **strictly** `spent > limit`. Landing exactly on the
    /// limit (`spent == limit`) is `.nearLimit`, not `.over` -- see
    /// `BudgetLineState`'s doc comment. The `spent <= limit` guard below is
    /// checked first, so it also correctly handles a zero limit: any
    /// positive spend against a `.zero` limit is already strictly greater
    /// than it and classifies as `.over` immediately, while zero spend
    /// against a zero limit passes the guard, computes `fraction == 0` (via
    /// `Money.fraction(of:)`'s zero-total guard, never `NaN`), and falls
    /// through to `.under`.
    private static func state(spent: Money, limit: Money) -> BudgetLineState {
        guard spent <= limit else { return .over }
        let fraction = spent.fraction(of: limit)
        return fraction >= nearLimitThreshold ? .nearLimit : .under
    }
}
