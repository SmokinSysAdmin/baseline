import Foundation

/// The direction of a ledger entry: money leaving the user's accounts
/// (`expense`), money arriving (`income`), or money moving between two of the
/// household's own accounts (`transferOut` of one, `transferIn` to the other).
///
/// A transfer changes an account's balance but is neither spending nor
/// income: it never has a category, and no budget, envelope, cash-flow or
/// Insights figure counts it. Credit card payments are the common case.
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum TransactionKind: String, CaseIterable, Codable, Hashable, Sendable {
    case expense
    case income
    case transferIn = "transfer_in"
    case transferOut = "transfer_out"

    /// What a person picks when typing an entry. Transfers are chosen
    /// separately, with a direction, so they are not in this list.
    static let spendingKinds: [TransactionKind] = [.expense, .income]

    /// Whether this entry only moves money between the household's own accounts.
    var isTransfer: Bool { self == .transferIn || self == .transferOut }

    /// The arithmetic sign to apply when folding a `Money` amount of this
    /// kind into a running total. `Money` itself only ever stores a
    /// non-negative magnitude (see `Money`'s doc comment); this is the single
    /// place direction is reintroduced.
    var sign: Int {
        switch self {
        case .income, .transferIn: return 1
        case .expense, .transferOut: return -1
        }
    }

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .expense:
            return "Expense"
        case .income:
            return "Income"
        case .transferIn:
            return "Transfer in"
        case .transferOut:
            return "Transfer out"
        }
    }
}
