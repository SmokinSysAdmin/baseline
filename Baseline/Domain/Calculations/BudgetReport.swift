import Foundation

/// How a single budget line, or an entire `BudgetReport`, stands relative to
/// its limit.
///
/// ## Why `.nearLimit` includes the exact boundary
/// `.over` means "spend has exceeded the limit" -- a fact about money
/// already gone. Landing exactly on the limit (`spent == limit`) has not
/// exceeded anything yet; the user has used every dollar they budgeted but
/// not one more. Classifying that as `.over` would tell a user they have
/// overspent on a day they have not, which is exactly the kind of
/// misleading-by-one-cent bug this calculator exists to avoid. So the
/// boundary belongs to `.nearLimit`, and `.over` requires *strictly*
/// exceeding the limit. See `BudgetProgressCalculatorTests
/// .testSpendingExactlyAtLimitIsNearLimitNotOver` for the pinned case.
enum BudgetLineState: String, Equatable, Sendable {
    /// Spend is below the near-limit threshold.
    case under

    /// Spend is at or above `BudgetProgressCalculator.nearLimitThreshold` of
    /// the limit, but has not exceeded it. Includes landing exactly on the
    /// limit -- see the boundary discussion above.
    case nearLimit

    /// Spend has strictly exceeded the limit.
    case over
}

/// One category's progress within a `BudgetReport`: how much was budgeted
/// for this category this month, how much has actually been spent against
/// it, and the derived remaining/fraction/state.
struct BudgetLine: Equatable, Sendable {
    /// The category this line tracks. Always non-nil: a `BudgetLimitSnapshot`
    /// with a `nil` categoryID (an orphaned limit) never produces a line --
    /// see `BudgetProgressCalculator.report(for:month:transactions:calendar:)`.
    let categoryID: UUID

    /// Display name, copied from the budget's limit snapshot at report time.
    let categoryName: String

    /// Icon symbol name, copied from the budget's limit snapshot.
    let symbolName: String

    /// Display color, as a hex string, copied from the budget's limit
    /// snapshot.
    let colorHex: String

    /// The spending cap for this category within the budget's period.
    let limit: Money

    /// Total expense spend counted against this category this month; see
    /// `BudgetProgressCalculator.counts(transaction:towardBudget:month:calendar:)`
    /// for exactly which transactions contribute.
    let spent: Money

    /// `limit - spent`. Deliberately **not clamped to zero**: a negative
    /// value is the whole point when a line is over -- it tells the user by
    /// how much, which a clamped `.zero` would hide.
    let remaining: Money

    /// `spent.fraction(of: limit)`, in `0...1` for on-budget spend and above
    /// `1.0` once overspent. Never `NaN`/`infinity`: `Money.fraction(of:)`
    /// returns exactly `0` for a zero-limit line (see its doc comment),
    /// which is why this is a non-optional `Double`.
    let fraction: Double

    /// This line's classification; see `BudgetLineState`.
    let state: BudgetLineState
}

/// The result of `BudgetProgressCalculator.report(for:month:transactions:calendar:)`:
/// one budget's progress for one month, ready to render on a budget detail
/// screen.
struct BudgetReport: Equatable, Sendable {
    /// The budget this report was computed for.
    let budgetID: UUID

    /// The budget's display name at report time.
    let budgetName: String

    /// The month this report covers.
    let month: MonthKey

    /// `budget.totalLimit` if the budget defines an aggregate cap, otherwise
    /// the sum of every valid (non-orphaned) per-category limit. `nil` only
    /// when the budget has neither an explicit `totalLimit` nor any valid
    /// per-category limits.
    let totalLimit: Money?

    /// Total expense spend counted across every category this budget
    /// tracks -- see `lines` and the calculator's `counts` policy. This is
    /// **not** every expense recorded in the month; it is spend against
    /// *this budget's* limited categories only, because "spent" on a budget
    /// means "spent against this budget", not "spent anywhere this month".
    let totalSpent: Money

    /// `totalLimit.map { $0 - totalSpent }`. `nil` exactly when `totalLimit`
    /// is `nil`, and not clamped to zero for the same reason `BudgetLine
    /// .remaining` is not clamped.
    let totalRemaining: Money?

    /// One entry per valid per-category limit this budget defines, sorted by
    /// `BudgetLimitSnapshot.sortIndex` ascending, then by `categoryName` for
    /// a deterministic tiebreak when two limits share a `sortIndex`.
    let lines: [BudgetLine]

    /// The worst state among `lines`: `.over` if any line is over, else
    /// `.nearLimit` if any line is near (and none are over), else `.under`.
    /// A budget with no lines at all reports `.under` -- there is nothing to
    /// be near or over.
    var overallState: BudgetLineState {
        if lines.contains(where: { $0.state == .over }) {
            return .over
        }
        if lines.contains(where: { $0.state == .nearLimit }) {
            return .nearLimit
        }
        return .under
    }
}
