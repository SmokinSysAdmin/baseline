import Foundation
import SwiftData

/// The persisted form of a budget.
///
/// See `AccountRecord`'s doc comment for the dumb-record policy every model
/// in this directory follows.
///
/// ## A budget is a template with a monthly recurrence flag, not one row per
/// month
/// The obvious model for "a monthly grocery budget" is to write a new row
/// every month. That invites an entire bug class: did anything create
/// October's row yet; what happens when the creation pass runs twice and
/// duplicates it; and what does it mean when the user edits September's
/// limit after October was already generated from the old value. So instead
/// a single row is the template:
///
/// * `startYear`/`startMonth` is the first month the budget applies to.
/// * `repeatsMonthly` says whether it re-applies every month after that, or
///   applies to the start month alone.
/// * `endYear`/`endMonth` optionally bounds the repetition, inclusive;
///   `nil` means indefinitely.
///
/// "Does this budget apply to month M" is then a *computation*
/// (`BudgetSnapshot.isActive(in:)`), evaluated on demand, and budget
/// progress is likewise always recomputed from the transactions in the
/// queried month. Nothing is cached per month, so nothing can fall out of
/// sync.
///
/// ## Why the month range is four `Int`s and not `MonthKey`
/// `MonthKey` is a `Codable` struct, and the dumb-record policy admits no
/// `Codable` structs as stored properties: they persist as opaque blobs that
/// `#Predicate` cannot filter or sort on. Storing year and month as plain
/// `Int`s keeps them queryable and sortable, and the mapping layer rebuilds
/// `MonthKey` values on the way out. The end month is a pair of `Int?`
/// because "no end" has to be representable; `endYear` and `endMonth` are
/// always both set or both `nil`, an invariant the mapping layer enforces
/// (a half-set pair is treated as "no end").
@Model
final class BudgetRecord {
    /// Stable identity, generated on creation and shared with
    /// `BudgetSnapshot.id` once mapped.
    var id: UUID = UUID()

    /// User-facing budget name, e.g. "Groceries" or "Monthly Essentials".
    var name: String = ""

    /// Calendar year of the first month this budget applies to.
    var startYear: Int = 2026

    /// 1-based month number of the first month this budget applies to.
    var startMonth: Int = 1

    /// Calendar year of the last month this budget applies to, inclusive, or
    /// `nil` for no end. Meaningful only when `repeatsMonthly` is `true`.
    var endYear: Int? = nil

    /// 1-based month number of the last month this budget applies to,
    /// inclusive, or `nil` for no end.
    var endMonth: Int? = nil

    /// Whether this budget re-applies every month from its start month
    /// onward (bounded by the end month), or applies only to the start
    /// month itself.
    var repeatsMonthly: Bool = true

    /// An aggregate cap across every category limit combined, in minor
    /// currency units, or `nil` when the budget is tracked purely
    /// per-category with no overall ceiling.
    var totalLimitMinorUnits: Int? = nil

    /// Display color as a hex string.
    var colorHex: String = "#0F5257"

    /// `true` while the user has not archived this budget. `false`
    /// overrides the month range entirely: an inactive budget applies to no
    /// month.
    var isActive: Bool = true

    /// Creation timestamp.
    var createdAt: Date = Date()

    /// The per-category caps this budget tracks.
    ///
    /// `.cascade` is correct here and is the only cascade in the schema: a
    /// `BudgetLimitRecord` is a child row that means nothing without its
    /// budget, so deleting the budget should take its limits with it. (A
    /// limit losing its *category* is different — that nullifies and the row
    /// survives as an orphan; see `CategoryRecord`.) Optional, as every
    /// to-many relationship here is.
    @Relationship(deleteRule: .cascade, inverse: \BudgetLimitRecord.budget)
    var limits: [BudgetLimitRecord]? = nil

    /// Creates a budget row.
    ///
    /// Relationships are deliberately not initializer parameters; the
    /// repository layer inserts the budget into a `ModelContext` first, then
    /// inserts each limit and assigns `limit.budget`. See
    /// `AccountRecord.init` for why.
    init(
        id: UUID = UUID(),
        name: String = "",
        startYear: Int = 2026,
        startMonth: Int = 1,
        endYear: Int? = nil,
        endMonth: Int? = nil,
        repeatsMonthly: Bool = true,
        totalLimitMinorUnits: Int? = nil,
        colorHex: String = "#0F5257",
        isActive: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.startYear = startYear
        self.startMonth = startMonth
        self.endYear = endYear
        self.endMonth = endMonth
        self.repeatsMonthly = repeatsMonthly
        self.totalLimitMinorUnits = totalLimitMinorUnits
        self.colorHex = colorHex
        self.isActive = isActive
        self.createdAt = createdAt
    }

    /// `limits` with its optionality unwrapped, for call sites that only
    /// want to iterate. Pure optional-unwrapping, no budget math.
    var limitsList: [BudgetLimitRecord] {
        limits ?? []
    }
}
