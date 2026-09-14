import Foundation

/// The window of time a report, insight, or filter is scoped to.
///
/// Backed by `String` rather than `Int` so raw values stay stable across
/// SwiftData schema migrations even if cases are ever reordered in source.
enum DateRangeScope: String, CaseIterable, Codable, Hashable, Sendable {
    case week
    case month
    case year

    /// Human-readable label for UI surfaces.
    var displayName: String {
        switch self {
        case .week:
            return "Week"
        case .month:
            return "Month"
        case .year:
            return "Year"
        }
    }
}
