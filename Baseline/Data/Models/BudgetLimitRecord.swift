import Foundation
import SwiftData

/// The persisted form of one category's spending cap inside a
/// `BudgetRecord`.
///
/// See `AccountRecord`'s doc comment for the dumb-record policy every model
/// in this directory follows.
///
/// ## Both relationships are child sides
/// This type is the child of *two* parents and therefore carries no
/// `@Relationship` annotation at all: `BudgetRecord.limits` (`.cascade`) and
/// `CategoryRecord.budgetLimits` (`.nullify`) are the annotated sides, and
/// each names its `inverse:` exactly once. Adding `inverse:` here as well
/// would be a compile error.
///
/// The asymmetry in those two delete rules is deliberate and is the whole
/// design:
///
/// * Deleting the **budget** deletes its limits — a cap with no budget is
///   meaningless.
/// * Deleting the **category** only nullifies `category`, leaving this row
///   alive as an "orphaned" limit. `BudgetLimitSnapshot` documents how an
///   orphan is displayed (from denormalized category name/symbol/color
///   captured at mapping time) and why it must never be matched against a
///   transaction's category id.
///
/// ## No denormalized category fields here
/// `BudgetLimitSnapshot` carries `categoryName`, `categorySymbolName` and
/// `categoryColorHex`, but this record does not: while the category still
/// exists the mapping layer reads them through the live relationship, and
/// once it is gone the UI shows a neutral "Uncategorized" treatment. Copying
/// them into storage would add three fields that can silently go stale after
/// a category rename — the opposite trade-off from
/// `TransactionRecord.currencyCode`, where the copy is load-bearing because
/// a ledger row must remain intelligible forever.
@Model
final class BudgetLimitRecord {
    /// Stable identity, generated on creation and shared with
    /// `BudgetLimitSnapshot.id` once mapped.
    var id: UUID = UUID()

    /// The spending cap for this category within the budget's period, in
    /// minor currency units.
    var limitMinorUnits: Int = 0

    /// User-controlled manual ordering within a budget's limit list. Lower
    /// sorts first.
    var sortIndex: Int = 0

    /// The owning budget, or `nil` if this row has not been attached yet.
    /// Child side: no annotation, no `inverse:` — `BudgetRecord.limits` owns
    /// the declaration.
    var budget: BudgetRecord? = nil

    /// The category this limit caps, or `nil` once that category is
    /// hard-deleted (`.nullify`). Child side; unannotated by design.
    var category: CategoryRecord? = nil

    /// Creates a budget limit row.
    ///
    /// Relationships are deliberately not initializer parameters; the
    /// repository layer inserts this row into a `ModelContext` first and
    /// assigns `budget`/`category` afterwards. See `AccountRecord.init` for
    /// why establishing a relationship pre-insert is unsafe.
    init(
        id: UUID = UUID(),
        limitMinorUnits: Int = 0,
        sortIndex: Int = 0
    ) {
        self.id = id
        self.limitMinorUnits = limitMinorUnits
        self.sortIndex = sortIndex
    }
}
