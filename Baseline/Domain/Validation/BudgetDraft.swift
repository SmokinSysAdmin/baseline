import Foundation

/// One category's proposed spending limit within a `BudgetDraft`.
///
/// ## Why this exists as its own type
/// `Baseline/Data/Services/BudgetService` deliberately manages limits one
/// row at a time via `setLimit`/`removeLimit` rather than accepting an array
/// on the draft -- see that service's doc comment for why (in short: so
/// saving a budget's name can never destroy its limits). `BudgetLimitDraft`
/// is therefore *not* read by `BudgetMapper.apply` or by
/// `BudgetService.create`/`update`; it exists so `BudgetDraft.limits` can
/// give an editor screen and `BudgetDraftValidator` a single in-memory view
/// of "every limit the user has configured so far" to validate as a whole
/// (no duplicate categories, at least one limit, none negative) before the
/// editor turns each entry into its own `setLimit` call.
struct BudgetLimitDraft: Equatable, Sendable {

    /// The category this limit applies to.
    var categoryID: UUID

    /// The spending cap for this category within the budget's period.
    /// Validated as non-negative by `BudgetDraftValidator` -- zero is a
    /// deliberate "no spend allowed" envelope, not an error.
    var limit: Money

    /// Manual ordering among a budget's limits. Lower sorts first.
    var sortIndex: Int

    init(categoryID: UUID, limit: Money, sortIndex: Int = 0) {
        self.categoryID = categoryID
        self.limit = limit
        self.sortIndex = sortIndex
    }
}

/// The user-editable fields of a budget, before it becomes a persisted
/// `BudgetRecord`.
///
/// ## Assumed shape
/// `name`, `startMonth`, `endMonth`, `repeatsMonthly`, `totalLimit` and
/// `colorHex` are the exact shape `Baseline/Data/Mapping/BudgetMapper.apply`
/// and `Baseline/Data/Services/BudgetService.create`/`update` read. `limits`
/// is **not** read by either -- see `BudgetLimitDraft`'s doc comment -- and
/// exists purely for `BudgetDraftValidator` and for an editor screen that
/// wants to validate a whole in-progress limit set before committing each
/// entry with `BudgetService.setLimit`.
struct BudgetDraft: Equatable, Sendable {

    /// User-facing budget name, e.g. "Groceries" or "Monthly Essentials".
    /// Validated non-empty (after trimming) and within
    /// `ValidationRules.maxNameLength` by `BudgetDraftValidator`.
    var name: String

    /// The first month this budget applies to.
    var startMonth: MonthKey

    /// The last month this budget applies to, inclusive, or `nil` to repeat
    /// indefinitely. `BudgetDraftValidator` requires `endMonth >= startMonth`
    /// when present; equal is valid (a one-month budget).
    var endMonth: MonthKey?

    /// Whether this budget re-applies every month from `startMonth` onward,
    /// or applies only to `startMonth` itself.
    var repeatsMonthly: Bool

    /// An overall cap across every category limit combined, or `nil` for no
    /// aggregate ceiling. Validated as non-negative when present.
    var totalLimit: Money?

    /// Display colour, as a `#RRGGBB` or `#RRGGBBAA` hex string.
    var colorHex: String

    /// Every per-category limit the user has configured so far. Validated as
    /// non-empty, free of duplicate categories, and free of negative limits.
    /// See this type's doc comment for why the persisted services never read
    /// this property.
    var limits: [BudgetLimitDraft]

    init(
        name: String,
        startMonth: MonthKey,
        endMonth: MonthKey? = nil,
        repeatsMonthly: Bool = true,
        totalLimit: Money? = nil,
        colorHex: String,
        limits: [BudgetLimitDraft] = []
    ) {
        self.name = name
        self.startMonth = startMonth
        self.endMonth = endMonth
        self.repeatsMonthly = repeatsMonthly
        self.totalLimit = totalLimit
        self.colorHex = colorHex
        self.limits = limits
    }
}
