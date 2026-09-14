import Foundation

/// An immutable, denormalized snapshot of a budget.
///
/// ## A budget is a template, not one row per month
/// The naive model for "a monthly grocery budget" is to create a new budget
/// row every month, but that invites a whole bug class: "did we remember to
/// create October's budget yet?", duplicate rows if the creation job runs
/// twice, and drift if the user edits September's limit after October's row
/// was already generated from the old value. Instead, a `BudgetSnapshot` is
/// a **template plus a monthly recurrence flag**: `startMonth` is where it
/// begins, `repeatsMonthly` says whether it re-applies every month after
/// that (optionally bounded by `endMonth`) or applies to `startMonth` alone,
/// and `isActive(in:)` answers "does this budget apply to a given month" by
/// computation, on demand, every time a screen needs it. Progress
/// (limit vs. actual spend) is likewise always computed fresh from
/// `TransactionSnapshot`s in the queried month, never cached per month, so
/// there is nothing to keep in sync when the user edits a limit.
struct BudgetSnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// User-facing budget name, e.g. "Groceries" or "Monthly Essentials".
    let name: String

    /// The first month this budget applies to.
    let startMonth: MonthKey

    /// The last month this budget applies to when `repeatsMonthly` is
    /// `true`, inclusive. `nil` means it repeats indefinitely. Ignored when
    /// `repeatsMonthly` is `false`.
    let endMonth: MonthKey?

    /// Whether this budget re-applies every month from `startMonth` onward
    /// (bounded by `endMonth`), or applies only to `startMonth` itself.
    let repeatsMonthly: Bool

    /// An overall cap across every category limit combined, or `nil` if the
    /// budget is tracked purely per-category with no aggregate ceiling.
    let totalLimit: Money?

    /// Display color, as a hex string.
    let colorHex: String

    /// `true` while the user has not archived/deleted this budget. A
    /// `false` value overrides everything else: an inactive budget never
    /// applies to any month, regardless of its month range.
    let isActive: Bool

    /// The per-category caps this budget tracks.
    let limits: [BudgetLimitSnapshot]

    init(
        id: UUID = UUID(),
        name: String,
        startMonth: MonthKey,
        endMonth: MonthKey? = nil,
        repeatsMonthly: Bool = true,
        totalLimit: Money? = nil,
        colorHex: String = "",
        isActive: Bool = true,
        limits: [BudgetLimitSnapshot] = []
    ) {
        self.id = id
        self.name = name
        self.startMonth = startMonth
        self.endMonth = endMonth
        self.repeatsMonthly = repeatsMonthly
        self.totalLimit = totalLimit
        self.colorHex = colorHex
        self.isActive = isActive
        self.limits = limits
    }

    /// Whether this budget applies to `month`.
    ///
    /// Evaluation order, each step short-circuiting the next:
    /// 1. `!isActive` -- never applies, regardless of month range.
    /// 2. `!repeatsMonthly` -- applies to `startMonth` only (`month ==
    ///    startMonth`), a single non-recurring budget period.
    /// 3. `repeatsMonthly` -- applies from `startMonth` onward, through
    ///    `endMonth` inclusive if set, or indefinitely if `endMonth` is
    ///    `nil`.
    func isActive(in month: MonthKey) -> Bool {
        guard isActive else { return false }
        guard repeatsMonthly else { return month == startMonth }
        guard month >= startMonth else { return false }
        if let endMonth {
            return month <= endMonth
        }
        return true
    }
}
