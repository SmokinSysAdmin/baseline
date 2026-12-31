import Foundation

/// The five top-level destinations, and the only things the tab bar can show.
///
/// ## Why an enum rather than integer tags
/// `TabView(selection:)` needs a `Hashable` tag per tab, and the cheap version
/// of that is `.tag(0)`, `.tag(1)`… which then leaks into every place that
/// wants to change tabs — a deep link, a "see all" button, a Shortcut in Phase
/// 2 — as a magic number nobody can read. A `String`-backed enum makes the
/// selection self-describing, makes an exhaustive `switch` possible, and gives
/// the router a type it cannot be handed a wrong value for.
///
/// ## Why `String`-backed specifically
/// So the case names can be written to storage (a "last opened tab" restore,
/// or a UI test's launch argument) without pinning them to declaration order.
/// Raw values must therefore never be renamed; reordering the cases is free,
/// renaming one is a silent behaviour change.
enum AppTab: String, CaseIterable, Hashable {

    /// Balance, today's spending, what is coming up.
    case home

    /// The full transaction list.
    ///
    /// Named `ledger` rather than `transactions` deliberately: `Transaction` is
    /// a banned type name in this project (it collides with
    /// `SwiftData`/`StoreKit`), and keeping the *vocabulary* consistent with
    /// that constraint means no type, route or tab ever has to be renamed
    /// around the collision later.
    case ledger

    /// Envelopes: what is set aside in each spending category. Named `budgets`
    /// because raw values are persisted and must never be renamed.
    case budgets

    /// Trends and category breakdowns.
    case insights

    /// Preferences, data, privacy.
    case settings

    /// The tab bar label. Single words: a tab bar has room for about ten
    /// characters before it truncates at large Dynamic Type sizes.
    var title: String {
        switch self {
        case .home: return "Home"
        case .ledger: return "Ledger"
        case .budgets: return "Envelopes"
        case .insights: return "Insights"
        case .settings: return "Settings"
        }
    }

    /// The SF Symbol for the tab bar.
    ///
    /// Every name here is on the ``IconCatalog`` allowlist, and that is a hard
    /// constraint rather than a preference: `Image(systemName:)` given a name
    /// that does not exist on the running OS draws **nothing** and reports
    /// nothing, and this project is authored without a simulator to notice a
    /// blank tab icon in. Staying inside the allowlist means
    /// ``IconCatalog/resolved(_:)`` can never have to substitute a question
    /// mark here.
    ///
    /// That rules out a few conventional choices (`list.bullet` for a ledger,
    /// `chart.pie.fill` for budgets) which are not on the list; the substitutes
    /// below are all long-standing symbols that read correctly at tab-bar size.
    var symbolName: String {
        switch self {
        case .home: return "house.fill"
        case .ledger: return "tray"
        case .budgets: return "target"
        case .insights: return "chart.bar.fill"
        case .settings: return "gearshape.fill"
        }
    }
}
