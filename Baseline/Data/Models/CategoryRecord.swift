import Foundation
import SwiftData

/// The persisted form of a budgeting category.
///
/// See `AccountRecord`'s doc comment for the dumb-record policy every model
/// in this directory follows (primitive stored types only, enums as `String`
/// raw values, money as `Int` minor units, no `@Attribute(.unique)`, no
/// business logic).
///
/// ## Why the name carries a `Record` suffix
/// A bare `Category` collides with category types in Foundation and
/// SwiftUI, exactly as a bare `Transaction` collides with
/// `SwiftUI.Transaction` and `StoreKit.Transaction` and a bare `Section`
/// collides with `SwiftUI.Section`. The resulting diagnostics are confusing
/// shadowing/ambiguity errors in any file that imports both modules, so
/// `Scripts/check_layering.py` fails the build if any type under
/// `Baseline/` is named `Transaction`, `Category` or `Section`.
///
/// ## Delete rules: `.nullify` everywhere, deliberately
/// All three relationships nullify. The critical one is `transactions`:
/// deleting a category must **never** delete the user's financial history.
/// A cascade there would silently destroy months of ledger entries when a
/// user tidies up their category list. Orphaned transactions keep their
/// denormalized amount, date, payee and currency, and the mapping layer
/// fills a snapshot's `categoryName` with whatever it recorded at the time.
/// `.deny` is never used anywhere in this schema — it is CloudKit
/// incompatible.
@Model
final class CategoryRecord {
    /// Stable identity, generated on creation and shared with
    /// `CategorySnapshot.id` once mapped.
    var id: UUID = UUID()

    /// User-facing category name, e.g. "Groceries" or "Salary".
    var name: String = ""

    /// SF Symbol name used for list and detail display.
    var symbolName: String = "tag.fill"

    /// Display color as a hex string.
    var colorHex: String = "#E8A33D"

    /// `CategoryKind.rawValue` — which transaction directions this category
    /// may tag. Always the property a predicate or sort descriptor
    /// references; read and write it through `kind` in app code.
    var kindRaw: String = CategoryKind.expense.rawValue

    /// `true` for the handful of categories seeded on first launch (e.g. an
    /// "Uncategorized" fallback) that the user may not rename or delete.
    var isSystem: Bool = false

    /// User-controlled manual ordering within category lists. Lower sorts
    /// first.
    var sortIndex: Int = 0

    /// `true` once the user archives this category. Archived categories are
    /// hidden from new-transaction pickers but remain visible in historical
    /// reports.
    var isArchived: Bool = false

    /// Creation timestamp, used as a stable tiebreaker when `sortIndex`
    /// values collide.
    var createdAt: Date = Date()

    /// Every transaction tagged with this category.
    ///
    /// `.nullify`, never `.cascade` — see this type's doc comment. Optional,
    /// as every to-many relationship here is.
    @Relationship(deleteRule: .nullify, inverse: \TransactionRecord.category)
    var transactions: [TransactionRecord]? = nil

    /// Every budget limit that caps spending in this category. Nullifying
    /// leaves the limit row "orphaned" with a `nil` category, which
    /// `BudgetLimitSnapshot` documents and handles rather than deleting the
    /// user's budget line.
    @Relationship(deleteRule: .nullify, inverse: \BudgetLimitRecord.category)
    var budgetLimits: [BudgetLimitRecord]? = nil

    /// Every recurring rule that tags its postings with this category.
    @Relationship(deleteRule: .nullify, inverse: \RecurringRuleRecord.category)
    var recurringRules: [RecurringRuleRecord]? = nil

    /// Creates a category row.
    ///
    /// Relationships are deliberately not initializer parameters; the
    /// repository layer inserts the object into a `ModelContext` first and
    /// assigns relationships afterwards. See `AccountRecord.init` for why.
    init(
        id: UUID = UUID(),
        name: String = "",
        symbolName: String = "tag.fill",
        colorHex: String = "#E8A33D",
        kindRaw: String = CategoryKind.expense.rawValue,
        isSystem: Bool = false,
        sortIndex: Int = 0,
        isArchived: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.kindRaw = kindRaw
        self.isSystem = isSystem
        self.sortIndex = sortIndex
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    /// `kindRaw` bridged to its enum. Computed, therefore not persisted:
    /// never reference it from a `#Predicate` or `SortDescriptor`.
    /// Unrecognized raw values fall back to `.expense` rather than trapping.
    var kind: CategoryKind {
        get { CategoryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// `transactions` with its optionality unwrapped.
    var transactionsList: [TransactionRecord] {
        transactions ?? []
    }

    /// `budgetLimits` with its optionality unwrapped.
    var budgetLimitsList: [BudgetLimitRecord] {
        budgetLimits ?? []
    }

    /// `recurringRules` with its optionality unwrapped.
    var recurringRulesList: [RecurringRuleRecord] {
        recurringRules ?? []
    }
}
