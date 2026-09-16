import SwiftData
import SwiftUI

/// The dashboard: what the user holds, how this month is going, what is about to land,
/// and what they last recorded.
///
/// ## Everything comes from `@Query`, nothing is fetched
/// Four queries, each a sort on a stored primitive with no `#Predicate` (banned
/// project-wide) and no relationship traversal, mapped to snapshots at the top of the
/// file so nothing below holds a `@Model` object. Because every write in the app saves on
/// the same `mainContext`, adding an entry, posting a rule, archiving an account or
/// editing a category updates this screen with no reload call anywhere — the same
/// argument `TransactionListView` and `AccountListView` are built on.
///
/// The categories query is not decoration: `RecurringRuleSnapshot` carries only ids for
/// its account and category, so ``HomeViewModel`` resolves the upcoming rows' names,
/// icons and colours from that list.
///
/// ## Why one hand-over instead of four
/// The four lists are bundled into a single `Equatable` ``HomeSnapshots`` and handed over
/// by one `onChange`. Four separate `onChange` modifiers would each have to re-send the
/// other three lists — the shape `AccountListView` already has to live with for two — and
/// every one of those sends is a chance to pass a stale copy of a list the modifier does
/// not itself watch.
///
/// ## Why this screen never binds the editor sheet
/// `AppRouter.isPresentingTransactionEditor` already has a `.sheet(isPresented:)` bound
/// to it in `TransactionListView`. A second modifier on the same `Bool` from a second tab
/// is the classic "the sheet appears twice, or never" failure — two presentation contexts
/// racing to own one flag. The first-run button here calls `router.open(.addTransaction)`
/// instead, which switches to the Ledger tab and lets the one owner present it.
struct HomeView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(AppRouter.self) private var router

    /// Watched only so returning from the background re-reads `Date()`. See the
    /// `onChange` pair at the bottom of ``body``.
    @Environment(\.scenePhase) private var scenePhase

    /// The user's own ordering, exactly as `SwiftDataAccountRepository` sorts.
    @Query(sort: \AccountRecord.sortIndex, order: .forward)
    private var accountRecords: [AccountRecord]

    /// Needed to put a name, an icon and a colour on each upcoming rule.
    @Query(sort: \CategoryRecord.sortIndex, order: .forward)
    private var categoryRecords: [CategoryRecord]

    /// The whole ledger. Balances are a fold over every entry and the month summary is a
    /// filter over it, so a slice would not be enough for either.
    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var transactionRecords: [TransactionRecord]

    /// Soonest-due first per the store's cached column. `RecurrenceScheduler` re-derives
    /// the real due dates, so this ordering only has to be deterministic.
    @Query(sort: \RecurringRuleRecord.nextDueDate, order: .forward)
    private var ruleRecords: [RecurringRuleRecord]

    @State private var viewModel = HomeViewModel()

    private var snapshots: HomeSnapshots {
        HomeSnapshots(
            accounts: AccountMapper.snapshots(from: accountRecords),
            categories: CategoryMapper.snapshots(from: categoryRecords),
            transactions: TransactionMapper.snapshots(from: transactionRecords),
            rules: RecurringRuleMapper.snapshots(from: ruleRecords)
        )
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Home")
        .toolbar { privacyToggle }
        // `initial: true` so the first body pass populates the screen; `replace` is
        // documented idempotent, so assigning an equal value cannot loop.
        //
        // `Date()` is re-read on every hand-over rather than captured once — but a
        // hand-over only happens when the queries change, so this modifier alone is not
        // enough to keep `now` honest. The scene-phase modifier below is the other half.
        .onChange(of: snapshots, initial: true) { _, updated in
            viewModel.replace(updated, now: Date(), calendar: appEnvironment.calendar)
        }
        // The overnight case, and the only thing that covers it.
        //
        // `onChange(of:initial:)` fires on appearance and then only when the compared
        // value CHANGES, so a dashboard left open with an unchanging ledger would keep
        // measuring against the instant it was opened: `monthTitle` would still name last
        // month after midnight on the 1st, and a bill that came due overnight would still
        // be drawn in the "upcoming" colour rather than the overdue one. Re-reading
        // `Date()` on every return to the foreground is what kills that.
        //
        // In `onChange` and never in `body`: assigning a fresh `Date()` during view
        // evaluation is the "Modifying state during view update" warning, and it is also
        // a redraw loop, because every pass would produce a new unequal value.
        // `PrivacySettingsView` refreshes biometric availability the same way.
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            viewModel.replace(snapshots, now: Date(), calendar: appEnvironment.calendar)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if viewModel.hasNothingYet {
            firstRun
        } else {
            dashboard
        }
    }

    /// The only thing on screen when there are no accounts, no entries and no rules.
    ///
    /// Deliberately alone: a dashboard of five cards all reading zero is not a summary,
    /// it is five ways of saying the same nothing, and it buries the one action that
    /// changes the situation.
    private var firstRun: some View {
        EmptyStateView(
            symbolName: "house.fill",
            title: "Your dashboard starts here",
            message: "Record what you spent or earned and this screen fills in: what you hold, how the month is going, and what is about to land.",
            actionTitle: "Add your first entry"
        ) {
            router.open(.addTransaction)
        }
        .frame(maxHeight: .infinity)
    }

    /// A column of cards rather than a `List`.
    ///
    /// Nothing here is a row in a homogeneous collection — the sections have different
    /// shapes, and two of them scroll sideways or draw their own separators — so a `List`
    /// would mean fighting its insets, backgrounds and separators on every one. Same
    /// choice `InsightsView` makes for the same reason.
    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                netWorthSection
                accountsSection
                monthSection
                upcomingSection
                recentSection
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
        }
    }

    // MARK: - Sections

    /// `unassignedTotals` is handed over beside the per-account totals, never folded into
    /// them: `AccountBalanceCalculator` cannot see an entry with no account, and the month
    /// card directly below counts those entries regardless, so leaving them off this card
    /// would make the two halves of this screen disagree about how much money exists.
    private var netWorthSection: some View {
        NetWorthCard(
            totals: viewModel.currencyTotals,
            unassignedTotals: viewModel.unassignedTotals,
            fallbackCurrencyCode: viewModel.displayCurrencyCode,
            hasMixedCurrencies: viewModel.hasMixedCurrencies,
            balancesHidden: appEnvironment.balancesHidden
        )
    }

    /// The stripe, omitted entirely when there are no open accounts.
    ///
    /// `accountBalances` is read **once** here and handed down as a finished dictionary.
    /// It folds the whole ledger on every read, so a tile calling `balance(for:)` itself
    /// would re-fold the ledger once per tile.
    @ViewBuilder
    private var accountsSection: some View {
        if !viewModel.stripeAccounts.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Accounts", trailingTitle: "Manage") {
                    showAccountManagement()
                }

                AccountStripe(
                    accounts: viewModel.stripeAccounts,
                    balances: viewModel.accountBalances,
                    hiddenCount: viewModel.hiddenAccountCount,
                    balancesHidden: appEnvironment.balancesHidden,
                    onSelect: { id in router.homePath.append(.account(id)) },
                    onShowMore: { showAccountManagement() }
                )
            }
        }
    }

    /// This month's income, spending and what is left of the two.
    ///
    /// The mixed-currency footnote sits **under** `IncomeExpenseCard` rather than inside
    /// it on purpose: that card is shared with the insights screen, which draws its own
    /// conclusions about currency, and widening its contract to carry a home-screen
    /// caveat would make one screen's copy the other screen's problem.
    private var monthSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: viewModel.monthTitle, trailingTitle: "Insights") {
                router.open(.insights)
            }

            IncomeExpenseCard(
                summary: viewModel.monthSummary,
                currencyCode: viewModel.displayCurrencyCode,
                balancesHidden: appEnvironment.balancesHidden
            )

            if viewModel.hasMixedCurrencies {
                Text(HomeStyle.mixedCurrencyMonthNote)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The next few recurring items owed a posting.
    ///
    /// The rows are shown **without** a Post button, and are not tappable. `UpcomingRow`
    /// offers the button only when handed an `onPost`, and this screen deliberately does
    /// not hand one over: posting writes a real ledger entry, and one-tap posting from a
    /// summary card is far too easy to hit by accident while scrolling past it. The
    /// screen that owns the rules is one tap away through "See all".
    @ViewBuilder
    private var upcomingSection: some View {
        if viewModel.hasUpcoming {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Coming up", trailingTitle: "See all") {
                    router.homePath.append(.upcoming)
                }

                HomeRowGroup(items: viewModel.upcoming) { entry in
                    UpcomingRow(
                        entry: entry,
                        balancesHidden: appEnvironment.balancesHidden,
                        now: viewModel.now,
                        calendar: appEnvironment.calendar
                    )
                }
            }
        }
    }

    /// The last handful of entries, newest first.
    ///
    /// Each row pushes onto *this* tab's stack rather than jumping to the Ledger tab, so
    /// a back swipe returns the reader to the dashboard they were half way down. "See
    /// all" is the deliberate exception: it is the one control here that means "leave
    /// this summary and go to the real list".
    @ViewBuilder
    private var recentSection: some View {
        if viewModel.hasRecentActivity {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Recent", trailingTitle: "See all") {
                    router.selectedTab = .ledger
                    router.reset(.ledger)
                }

                HomeRowGroup(items: viewModel.recentActivity) { snapshot in
                    NavigationLink(value: HomeRoute.transactionDetail(snapshot.id)) {
                        TransactionRow(
                            snapshot: snapshot,
                            balancesHidden: appEnvironment.balancesHidden
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Chrome

    /// Privacy mode, from the one screen where every figure is on display at once.
    ///
    /// The label is written out rather than left to VoiceOver's reading of the glyph: an
    /// eye with a slash through it is not self-describing, and the two states have to be
    /// distinguishable without sight. Both symbols are on `IconCatalog`'s utility
    /// allowlist — a name that is not would render as a question mark at runtime with no
    /// build error to catch it.
    @ToolbarContentBuilder
    private var privacyToggle: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                appEnvironment.balancesHidden.toggle()
            } label: {
                Image(
                    systemName: IconCatalog.resolved(
                        appEnvironment.balancesHidden ? "eye.slash.fill" : "eye.fill"
                    )
                )
                .foregroundStyle(Palette.brand)
            }
            .accessibilityLabel(appEnvironment.balancesHidden ? "Show balances" : "Hide balances")
        }
    }

    /// Opens the accounts screen, which lives under Settings.
    ///
    /// The path is **replaced** rather than appended, for the same reason
    /// `AppRouter.open(_:)` replaces: a user who taps Manage five times should end up on
    /// the accounts screen, not five copies of it deep.
    private func showAccountManagement() {
        router.selectedTab = .settings
        router.settingsPath = [.accounts]
    }
}

#Preview {
    NavigationStack { HomeView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
