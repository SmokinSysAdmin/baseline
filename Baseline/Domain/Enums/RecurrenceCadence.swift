import Foundation

/// How often a recurring transaction or budget repeats.
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum RecurrenceCadence: String, CaseIterable, Codable, Hashable, Sendable {
    case weekly
    case biweekly
    case monthly
    case yearly

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .weekly:
            return "Weekly"
        case .biweekly:
            return "Every 2 Weeks"
        case .monthly:
            return "Monthly"
        case .yearly:
            return "Yearly"
        }
    }
}
