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
/// ## The placeholders
/// Every destination below is a placeholder. The point of this file right now is
/// a shell that links, runs and navigates; the feature views replace the
/// placeholders one at a time, and each replacement is a single line inside the
/// relevant `navigationDestination` closure.
struct MainTabView: View {

    private let router: AppRouter

    init(router: AppRouter) {
        self.router = router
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

    // MARK: - Tabs

    private func homeTab(path: Binding<[HomeRoute]>) -> some View {
        NavigationStack(path: path) {
            // TODO: replaced by HomeView
            RoutePlaceholderView(tab: .home, title: AppTab.home.title)
                .navigationDestination(for: HomeRoute.self) { route in
                    // TODO: replaced by UpcomingListView
                    RoutePlaceholderView(tab: .home, title: route.label)
                }
        }
        .tabItem { tabLabel(.home) }
        .tag(AppTab.home)
    }

    private func ledgerTab(path: Binding<[LedgerRoute]>) -> some View {
        NavigationStack(path: path) {
            // TODO: replaced by LedgerView
            RoutePlaceholderView(tab: .ledger, title: AppTab.ledger.title)
                .navigationDestination(for: LedgerRoute.self) { route in
                    // TODO: replaced by TransactionDetailView / AccountLedgerView /
                    // CategoryLedgerView, switched on `route`
                    RoutePlaceholderView(tab: .ledger, title: route.label)
                }
        }
        .tabItem { tabLabel(.ledger) }
        .tag(AppTab.ledger)
    }

    private func budgetsTab(path: Binding<[BudgetsRoute]>) -> some View {
        NavigationStack(path: path) {
            // TODO: replaced by BudgetsView
            RoutePlaceholderView(tab: .budgets, title: AppTab.budgets.title)
                .navigationDestination(for: BudgetsRoute.self) { route in
                    // TODO: replaced by BudgetDetailView
                    RoutePlaceholderView(tab: .budgets, title: route.label)
                }
        }
        .tabItem { tabLabel(.budgets) }
        .tag(AppTab.budgets)
    }

    private func insightsTab(path: Binding<[InsightsRoute]>) -> some View {
        NavigationStack(path: path) {
            // TODO: replaced by InsightsView
            RoutePlaceholderView(tab: .insights, title: AppTab.insights.title)
                .navigationDestination(for: InsightsRoute.self) { route in
                    // TODO: replaced by CategoryDetailView
                    RoutePlaceholderView(tab: .insights, title: route.label)
                }
        }
        .tabItem { tabLabel(.insights) }
        .tag(AppTab.insights)
    }

    private func settingsTab(path: Binding<[SettingsRoute]>) -> some View {
        NavigationStack(path: path) {
            // TODO: replaced by SettingsView
            RoutePlaceholderView(tab: .settings, title: AppTab.settings.title)
                .navigationDestination(for: SettingsRoute.self) { route in
                    // TODO: replaced by AccountListView / CategoryListView /
                    // RecurringListView / PrivacySettingsView / DataSettingsView /
                    // AboutView, switched on `route`
                    RoutePlaceholderView(tab: .settings, title: route.label)
                }
        }
        .tabItem { tabLabel(.settings) }
        .tag(AppTab.settings)
    }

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
    MainTabView(router: PreviewSupport.router)
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .tint(Palette.accent)
        .preferredColorScheme(.dark)
}
