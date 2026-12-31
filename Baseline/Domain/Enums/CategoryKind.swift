import Foundation

/// Which `TransactionKind`s a budgeting category is permitted to tag.
///
/// A category tagged `.both` (e.g. "Transfers") can appear on either an
/// expense or an income entry; `.expense` and `.income` restrict a category
/// to a single direction so the UI can filter category pickers correctly.
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum CategoryKind: String, CaseIterable, Codable, Hashable, Sendable {
    case expense
    case income
    case both

    /// Whether a category of this kind may be applied to a transaction of
    /// the given `TransactionKind`.
    func allows(_ kind: TransactionKind) -> Bool {
        // A transfer is not spending or income, so no category fits it.
        if kind.isTransfer { return false }
        switch self {
        case .both:
            return true
        case .expense:
            // Money in on a spending category is a refund: it goes back into
            // that category's envelope.
            return kind == .expense || kind == .income
        case .income:
            return kind == .income
        }
    }

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .expense:
            return "Expense"
        case .income:
            return "Income"
        case .both:
            return "Both"
        }
    }
}
