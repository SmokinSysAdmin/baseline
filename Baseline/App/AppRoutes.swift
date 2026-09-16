import Foundation

/// The pushable destinations of each tab, one enum per navigation stack.
///
/// ## Two rules hold for every route in this file
///
/// **1. A route carries identifiers and value types only — never a `@Model`
/// object.** Pushing a SwiftData model into a navigation path is a reliable
/// crash: the path outlives the screen (it is state, not view hierarchy), and
/// when the pushed object is deleted — by the user on another screen, by a
/// cascade, by a sync — the path still holds a reference to a now-invalid
/// managed object, and the next time SwiftUI rebuilds the destination it reads
/// a deleted object and traps. A `UUID` cannot go stale: the destination
/// re-fetches, finds nothing, and shows "this is no longer here", which is a
/// screen rather than a crash report.
///
/// **2. Each enum is `Hashable` and nothing more.** `NavigationStack`'s typed
/// `navigationDestination(for:)` only needs `Hashable`, and adding `Codable`
/// for state restoration would mean every future case has to stay decodable
/// forever — a promise worth making once there is something to restore, not
/// before.
///
/// ## Why five enums instead of one
/// A single `AppRoute` enum would compile, but each tab's stack would then
/// accept destinations that belong to a different tab — pushing a budget onto
/// the settings stack would be a legal program. Five small enums make each
/// stack's alphabet explicit, so the compiler rejects the mistake instead of
/// the reviewer having to.

/// Destinations reachable from the Home tab.
///
/// The home screen is a summary of four other features, so it pushes onto its
/// *own* stack rather than jumping the user to another tab: tapping a recent
/// entry here should leave them one back-swipe from the dashboard they were
/// reading, not stranded at the root of the Ledger tab with their place lost.
/// That is why `transactionDetail` and `account` are duplicated here rather
/// than reused from ``LedgerRoute`` — the same destination, reached from a
/// different stack, is a different route.
enum HomeRoute: Hashable {

    /// The full list of upcoming recurring items.
    case upcoming

    /// One transaction, by id.
    case transactionDetail(UUID)

    /// One account, by id.
    case account(UUID)

    /// A short human label, used by the placeholder destinations until the real
    /// feature views land.
    var label: String {
        switch self {
        case .upcoming: return "Upcoming"
        case .transactionDetail(let id): return "Transaction \(Self.shortID(id))"
        case .account(let id): return "Account \(Self.shortID(id))"
        }
    }

    /// First block of a UUID, which is enough to tell two placeholder screens
    /// apart without printing 36 characters into a title.
    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.prefix(8))
    }
}

/// Destinations reachable from the Ledger tab.
enum LedgerRoute: Hashable {

    /// One transaction, by id.
    case transactionDetail(UUID)

    /// Every transaction for one account, by account id.
    case accountLedger(UUID)

    /// Every transaction for one category, by category id.
    case categoryLedger(UUID)

    var label: String {
        switch self {
        case .transactionDetail(let id): return "Transaction \(Self.shortID(id))"
        case .accountLedger(let id): return "Account \(Self.shortID(id))"
        case .categoryLedger(let id): return "Category \(Self.shortID(id))"
        }
    }

    /// First block of a UUID, which is enough to tell two placeholder screens
    /// apart without printing 36 characters into a title.
    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.prefix(8))
    }
}

/// Destinations reachable from the Budgets tab.
enum BudgetsRoute: Hashable {

    /// One budget, by id.
    case budgetDetail(UUID)

    var label: String {
        switch self {
        case .budgetDetail(let id): return "Budget \(id.uuidString.prefix(8))"
        }
    }
}

/// Destinations reachable from the Insights tab.
enum InsightsRoute: Hashable {

    /// One category's breakdown, by category id.
    case categoryDetail(UUID)

    var label: String {
        switch self {
        case .categoryDetail(let id): return "Category \(id.uuidString.prefix(8))"
        }
    }
}

/// Destinations reachable from the Settings tab.
///
/// All cases are payload-free: every settings screen manages a whole
/// collection, so there is no identifier to carry.
enum SettingsRoute: Hashable {

    /// Manage accounts.
    case accounts

    /// Manage categories.
    case categories

    /// Manage recurring rules.
    case recurring

    /// App lock and balance privacy.
    case privacy

    /// Export, import, reset.
    case data

    /// Version and acknowledgements.
    case about

    var label: String {
        switch self {
        case .accounts: return "Accounts"
        case .categories: return "Categories"
        case .recurring: return "Recurring"
        case .privacy: return "Privacy"
        case .data: return "Data"
        case .about: return "About"
        }
    }
}
