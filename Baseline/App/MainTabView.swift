import Foundation
import SwiftUI

/// The five-tab shell: one `NavigationStack` per tab, each bound to its own
/// typed path on ``AppRouter``.
///
/// ## Why the classic `.tabItem { Label(…) }` / `.tag(…)` API
/// iOS 18 added a `Tab { }` builder and a `TabView(role:)` initializer, and both
/// are avoided here. The classic form has compiled unchanged since iOS 13, its
/// selection semantics are understood, and it behaves identically on every SDK
/// this project might be built with — which matters a great deal for a codebase
/// that is authored without a compiler and first compiled on CI. The newer
/// spellings also change presentation on iPad and macOS in ways that would need
/// a device to evaluate. There is nothing this app needs that the classic API
/// cannot express.
///
/// ## Why `navigationDestination(for:)` is declared once, at each stack's root
/// `navigationDestination` is resolved by walking *up* from the pushed value to
/// the nearest enclosing stack, and a declaration that sits inside a child view
/// only exists while that child is on screen. Declaring destinations deep in a
/// hierarchy is therefore the classic source of "A NavigationLink is presenting
/// a value of type X but there is no matching navigationDestination" — the
/// destination was mounted when the link was tapped and unmounted by the time
/// the path changed. One declaration per stack, at the root, cannot fail that
/// way: the root is alive for as long as the stack is.
///
/// That rule is what makes each closure below a `switch` rather than a set of
/// scattered modifiers: one declaration per route *type*, and the compiler
/// checks the switch is exhaustive, so a case added to ``AppRoutes`` cannot
/// quietly become a route that pushes nothing.
///
/// ## What is still a placeholder, and why
/// Three arms, and all three are gaps in the *feature set* rather than gaps in
/// this file: `LedgerRoute.categoryLedger`, `InsightsRoute.categoryDetail` and
/// `SettingsRoute.data` have no screen to open yet. Each is commented at its
/// arm. Everything else opens the real view.
///
/// ## Why the dependencies are parameters and not environment lookups
/// ``SettingsView`` and ``PrivacySettingsView`` take their objects as
/// initializer arguments — they seed `@State` view models in `init`, and
/// `@Environment` is not readable from an `init`. Reading them back out of the
/// environment here would mean a non-optional `@Environment` lookup that *traps*
/// if an injection line is ever forgotten, turning a missing line into a crash
/// where a parameter makes it a build error. ``RootView`` already holds both
/// objects and hands them straight down.
struct MainTabView: View {

    private let router: AppRouter
    private let appEnvironment: AppEnvironment
    private let lockController: AppLockController

    /// - Parameters:
    ///   - router: Owns the selected tab and each stack's path.
    ///   - appEnvironment: Needed by the settings screens, which take it as an
    ///     argument, and by the Budgets destination, which has to name a month.
    ///   - lockController: Needed by the two settings screens that report or
    ///     change the app-lock preference. Nothing in this file reads it.
    init(
        router: AppRouter,
        appEnvironment: AppEnvironment,
        lockController: AppLockController
    ) {
        self.router = router
        self.appEnvironment = appEnvironment
        self.lockController = lockController
    }

    var body: some View {
        // `@Bindable` is how a view derives bindings from an `@Observable`
        // object it does not own. The router is a shared reference held by the
        // app, not view state, so it is neither `@State` nor `@StateObject`; the
        // local declaration below is the documented way to get `$router.…` out
        // of it.
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            homeTab(path: $router.homePath)
            ledgerTab(path: $router.ledgerPath)
            budgetsTab(path: $router.budgetsPath)
            insightsTab(path: $router.insightsPath)
            settingsTab(path: $router.settingsPath)
        }
    }

    // MARK: - Home

    private func homeTab(path: Binding<[HomeRoute]>) -> some View {
        NavigationStack(path: path) {
            HomeView()
                .navigationDestination(for: HomeRoute.self) { route in
                    switch route {
                    case .upcoming:
                        // The same screen the Settings tab reaches, pushed onto
                        // *this* stack instead — see ``HomeRoute``'s note on why
                        // a shared destination reached from a different stack is
                        // a different route.
                        RecurringListView()

                    case .transactionDetail(let id):
                        TransactionDetailView(transactionID: id)

                    case .account(let id):
                        AccountDetailView(accountID: id)
                    }
                }
        }
        .tabItem { tabLabel(.home) }
        .tag(AppTab.home)
    }

    // MARK: - Ledger

    private func ledgerTab(path: Binding<[LedgerRoute]>) -> some View {
        NavigationStack(path: path) {
            TransactionListView()
                .navigationDestination(for: LedgerRoute.self) { route in
                    switch route {
                    case .transactionDetail(let id):
                        TransactionDetailView(transactionID: id)

                    case .accountLedger(let id):
                        // `AccountDetailView` *is* the account ledger: it shows
                        // the account's balance and its own entries. There is no
                        // separate list screen to open and there does not need to
                        // be one.
                        AccountDetailView(accountID: id)

                    case .categoryLedger:
                        // The one real gap in this tab. No `CategoryLedgerView`
                        // exists — `CategoryListView` manages categories, it does
                        // not list one category's entries — and nothing in the app
                        // pushes this case today; it is reachable only by someone
                        // writing `ledgerPath.append(.categoryLedger(id))`. The
                        // placeholder stays so that adding the screen is a
                        // one-line edit here rather than a route to invent.
                        RoutePlaceholderView(tab: .ledger, title: route.label)
                    }
                }
        }
        .tabItem { tabLabel(.ledger) }
        .tag(AppTab.ledger)
    }

    // MARK: - Budgets

    private func budgetsTab(path: Binding<[BudgetsRoute]>) -> some View {
        // Envelopes took this tab's place, as on the website. The case keeps its
        // `budgets` name (raw values are persisted); a budget deep link still
        // opens that budget on top of it.
        NavigationStack(path: path) {
            EnvelopesView()
                .navigationDestination(for: BudgetsRoute.self) { route in
                    switch route {
                    case .budgetDetail(let id):
                        BudgetDetailView(budgetID: id, month: deepLinkMonth)
                    }
                }
        }
        .tabItem { tabLabel(.budgets) }
        .tag(AppTab.budgets)
    }

    /// The month a budget opened *from a route* lands on.
    ///
    /// ## Why this exists at all
    /// ``BudgetDetailView`` is opened with an id **and** a month, because landing
    /// on "today" after the user stepped back to last March would throw away the
    /// navigation they had just done. ``BudgetListView`` honours that by pushing a
    /// view-based `NavigationLink` carrying its own displayed month, so the
    /// ordinary tap never comes through here.
    ///
    /// `BudgetsRoute.budgetDetail` carries a `UUID` and nothing else, by the rule
    /// in `AppRoutes.swift` that a route holds identifiers only. The only thing
    /// that pushes it is `AppRouter.open(.budget(id))` — a deep link, and in Phase
    /// 2 a widget or a Shortcut. "Show me this budget" with no month attached can
    /// only mean the current one, so that is what this returns.
    ///
    /// `appEnvironment.calendar` rather than `.current`: it carries the user's
    /// week-start override, and a month boundary derived from a different calendar
    /// than the list uses would open a deep link on a month the list does not
    /// agree exists.
    private var deepLinkMonth: MonthKey {
        MonthKey(date: Date(), calendar: appEnvironment.calendar)
    }

    // MARK: - Insights

    private func insightsTab(path: Binding<[InsightsRoute]>) -> some View {
        NavigationStack(path: path) {
            InsightsView()
                .navigationDestination(for: InsightsRoute.self) { route in
                    switch route {
                    case .categoryDetail:
                        // No per-category drill-down screen exists yet. The
                        // breakdown rows on `InsightsView` are informational and
                        // do not link anywhere, so nothing pushes this case — it
                        // is the route reserved for the screen, not a screen the
                        // route lost.
                        RoutePlaceholderView(tab: .insights, title: route.label)
                    }
                }
        }
        .tabItem { tabLabel(.insights) }
        .tag(AppTab.insights)
    }

    // MARK: - Settings

    private func settingsTab(path: Binding<[SettingsRoute]>) -> some View {
        NavigationStack(path: path) {
            SettingsView(environment: appEnvironment, lockController: lockController)
                .navigationDestination(for: SettingsRoute.self) { route in
                    switch route {
                    case .accounts:
                        AccountListView()

                    case .categories:
                        CategoryListView()

                    case .recurring:
                        RecurringListView()

                    case .privacy:
                        PrivacySettingsView(
                            environment: appEnvironment,
                            lockController: lockController
                        )

                    case .data:
                        // Deliberately unreachable, and ``SettingsView`` documents
                        // the matching decision not to draw a row for it: nothing
                        // in the app exports, imports or resets anything, and CSV
                        // is explicitly out of Phase 1. An unlinked case is a
                        // to-do; a row that opens a screen with no working
                        // controls on it is a bug report. Phase 2 fills both in
                        // together.
                        RoutePlaceholderView(tab: .settings, title: route.label)

                    case .about:
                        AboutView()
                    }
                }
        }
        .tabItem { tabLabel(.settings) }
        .tag(AppTab.settings)
    }

    // MARK: - Chrome

    /// One place that builds a tab-bar label, so the icon allowlist is applied
    /// uniformly and the title never drifts from ``AppTab/title``.
    private func tabLabel(_ tab: AppTab) -> some View {
        Label(tab.title, systemImage: IconCatalog.resolved(tab.symbolName))
    }
}

/// A stand-in screen, used everywhere a feature view has not landed yet.
///
/// Deliberately trivial: it takes two strings, renders an existing design-system
/// component, and has no dependencies at all. A placeholder that grew logic
/// would be a placeholder somebody has to *port* rather than delete.
private struct RoutePlaceholderView: View {

    let tab: AppTab
    let title: String

    var body: some View {
        EmptyStateView(
            symbolName: tab.symbolName,
            title: title,
            message: "This screen is next in line. The tab bar, the navigation stacks and the data layer underneath them are already wired up."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
        .navigationTitle(title)
    }
}

#Preview {
    MainTabView(
        router: PreviewSupport.router,
        appEnvironment: PreviewSupport.environment,
        lockController: PreviewSupport.lockController
    )
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .environment(PreviewSupport.lockController)
    .tint(Palette.accent)
    .preferredColorScheme(.dark)
}
