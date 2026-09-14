import Foundation

/// A single category's spending limit within a `BudgetSnapshot`.
///
/// ## Why `categoryID` can be `nil`
/// A limit is created pointing at a real category, but categories can later
/// be hard-deleted. Rather than cascading that delete into silently removing
/// the user's budget line (and its historical progress), the limit survives
/// with `categoryID == nil` -- "orphaned" -- while keeping the denormalized
/// `categoryName`/`categorySymbolName`/`categoryColorHex` so the row still
/// renders something meaningful. Every calculator that folds limits into a
/// budget total must treat a `nil` `categoryID` defensively: it can still be
/// *displayed*, but it can never be matched against a transaction's
/// `categoryID` (which would either match nothing, since no transaction has
/// a `nil` category id it was assigned to, or -- worse -- match every
/// uncategorized transaction, which is not what an orphaned limit means).
struct BudgetLimitSnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// The spending cap for this category within the budget's period.
    let limit: Money

    /// The category this limit tracks, or `nil` if orphaned; see above.
    let categoryID: UUID?

    /// The category's display name at snapshot time.
    let categoryName: String

    /// The category's icon symbol name at snapshot time.
    let categorySymbolName: String

    /// The category's color, as a hex string, at snapshot time.
    let categoryColorHex: String

    /// User-controlled manual ordering within a budget's limit list. Lower
    /// sorts first.
    let sortIndex: Int

    init(
        id: UUID = UUID(),
        limit: Money,
        categoryID: UUID? = nil,
        categoryName: String = "",
        categorySymbolName: String = "",
        categoryColorHex: String = "",
        sortIndex: Int = 0
    ) {
        self.id = id
        self.limit = limit
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.categorySymbolName = categorySymbolName
        self.categoryColorHex = categoryColorHex
        self.sortIndex = sortIndex
    }
}
