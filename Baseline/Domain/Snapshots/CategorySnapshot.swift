import Foundation

/// An immutable, denormalized snapshot of a budgeting category, decoupled
/// from SwiftData so calculators and view models can construct and compare
/// category data without touching the persistence stack. See
/// `TransactionSnapshot`'s doc comment for the full rationale behind the
/// snapshot pattern used throughout this directory.
struct CategorySnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// User-facing category name, e.g. "Groceries" or "Salary".
    let name: String

    /// Which `TransactionKind`(s) this category may be applied to; see
    /// `CategoryKind.allows(_:)`.
    let kind: CategoryKind

    /// Icon symbol name for list/detail display.
    let symbolName: String

    /// Display color, as a hex string.
    let colorHex: String

    /// `true` for a handful of categories the app seeds on first launch
    /// (e.g. an "Uncategorized" fallback) that the user cannot rename or
    /// delete, distinguishing them from user-created categories.
    let isSystem: Bool

    /// User-controlled manual ordering within category lists. Lower sorts
    /// first.
    let sortIndex: Int

    /// `true` once the user archives this category. Archived categories are
    /// excluded from new-transaction pickers but remain visible in
    /// historical reports so past entries are never orphaned from their
    /// category name.
    let isArchived: Bool

    init(
        id: UUID = UUID(),
        name: String,
        kind: CategoryKind,
        symbolName: String = "",
        colorHex: String = "",
        isSystem: Bool = false,
        sortIndex: Int = 0,
        isArchived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.isSystem = isSystem
        self.sortIndex = sortIndex
        self.isArchived = isArchived
    }
}
