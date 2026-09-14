import Foundation

/// The direction of a ledger entry: money leaving the user's accounts
/// (`expense`) or money arriving (`income`).
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum TransactionKind: String, CaseIterable, Codable, Hashable, Sendable {
    case expense
    case income

    /// The arithmetic sign to apply when folding a `Money` amount of this
    /// kind into a running total. `Money` itself only ever stores a
    /// non-negative magnitude (see `Money`'s doc comment); this is the single
    /// place direction is reintroduced.
    var sign: Int {
        self == .income ? 1 : -1
    }

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .expense:
            return "Expense"
        case .income:
            return "Income"
        }
    }
}
