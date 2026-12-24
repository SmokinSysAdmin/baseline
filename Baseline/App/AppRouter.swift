import Foundation
import Observation

/// Owns *where the user is*: which tab is selected and what is pushed on top of
/// it.
///
/// ## Why the app has a router at all
/// Navigation state that lives inside a view is navigation state nothing else
/// can reach. A deep link, a notification tap, a "see all" button three screens
/// down, and — from Phase 2 — a widget, a Shortcut or a Control Center control
/// all need to say "show this thing", and none of them is in a position to reach
/// into a view's `@State`. Hoisting selection and paths into one observable
/// object makes every one of those a single call to ``open(_:)``.
///
/// ## Typed arrays, never `NavigationPath`
/// Each tab keeps a `[SomeRoute]` rather than a `NavigationPath`.
/// `NavigationPath` is type-erased, which sounds like flexibility and is
/// actually the loss of the one guarantee worth having here: with a typed array
/// the compiler rejects pushing a budget route onto the settings stack, and the
/// matching `navigationDestination(for:)` is exhaustive by construction. With a
/// type-erased path, a mismatched push compiles and fails at runtime as a blank
/// screen. Type erasure earns its keep when a stack's alphabet is genuinely open
/// (a document browser, a plug-in host); this app has five closed alphabets, all
/// declared in `AppRoutes.swift`.
///
/// ## Phase 2 uses this unchanged
/// ``open(_:)`` is the single entry point for external navigation, and it takes
/// a ``DeepLink`` — the same value `DeepLinkParser` already produces from a
/// `baseline://` URL. When Phase 2 registers the URL scheme and adds widgets,
/// Shortcuts or Control Center controls, each of them hands a URL to the parser
/// and the result to this method. Nothing in this type has to change, and no
/// feature view needs to learn where the navigation came from.
@Observable
@MainActor
final class AppRouter {

    /// The selected tab.
    var selectedTab: AppTab = .home

    /// Home's stack.
    var homePath: [HomeRoute] = []

    /// Ledger's stack.
    var ledgerPath: [LedgerRoute] = []

    /// Budgets' stack.
    var budgetsPath: [BudgetsRoute] = []

    /// Insights' stack.
    var insightsPath: [InsightsRoute] = []

    /// Settings' stack.
    var settingsPath: [SettingsRoute] = []

    /// Whether the transaction editor should be presented over the Ledger tab.
    ///
    /// The one destination in the app that is *not* a pushed route, because
    /// "add a transaction" is a modal task with a cancel: pushing it would let
    /// the user swipe back mid-entry and leave a half-filled form in the stack.
    /// It lives here rather than in a view's `@State` for the same reason the
    /// paths do — ``DeepLink/addTransaction`` has to be able to raise it, and a
    /// widget or Shortcut will have to in Phase 2.
    var isPresentingTransactionEditor: Bool = false

    /// Raised to make the Ledger show only lines not yet reconciled; the
    /// ledger applies it to its filters and lowers it again.
    var wantsUnreconciledLines: Bool = false

    init() {}

    /// Pops `tab` back to its root.
    ///
    /// Used by a repeat tap on the selected tab and by ``open(_:)`` before it
    /// installs a new path, so a deep link never lands the user on a screen with
    /// somebody else's back stack behind it.
    func reset(_ tab: AppTab) {
        switch tab {
        case .home: homePath = []
        case .ledger: ledgerPath = []
        case .budgets: budgetsPath = []
        case .insights: insightsPath = []
        case .settings: settingsPath = []
        }
    }

    /// Opens the Ledger filtered to the lines not yet reconciled, from the
    /// Envelopes tab's "waiting to be reconciled" link.
    func showUnreconciledLines() {
        selectedTab = .ledger
        ledgerPath = []
        wantsUnreconciledLines = true
    }

    /// Navigates to whatever `link` names.
    ///
    /// The contract is deliberately narrow and worth stating: this selects the
    /// owning tab and **replaces** that tab's path — it never appends. A deep
    /// link means "show me this", not "show me this on top of whatever I was
    /// doing", and appending would build up an unbounded stack for a user who
    /// taps the same widget five times.
    ///
    /// Other tabs' paths are left alone on purpose, so switching away and back
    /// returns the user to where they were.
    func open(_ link: DeepLink) {
        switch link {
        case .addTransaction:
            selectedTab = .ledger
            ledgerPath = []
            isPresentingTransactionEditor = true

        case .budget(let id):
            selectedTab = .budgets
            budgetsPath = [.budgetDetail(id)]

        case .account(let id):
            selectedTab = .ledger
            ledgerPath = [.accountLedger(id)]

        case .insights:
            selectedTab = .insights
            insightsPath = []
        }
    }
}
