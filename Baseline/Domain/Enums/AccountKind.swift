import Foundation

/// The kind of financial account a balance or transaction belongs to.
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum AccountKind: String, CaseIterable, Codable, Hashable, Sendable {
    case cash
    case card

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .cash:
            return "Cash"
        case .card:
            return "Card"
        }
    }
}
