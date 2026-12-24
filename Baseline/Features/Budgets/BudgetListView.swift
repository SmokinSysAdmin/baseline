import SwiftUI

/// A previous/next stepper over a single month, with the month named between the
/// two controls.
///
/// Shared by the budgets list and the budget detail screen, which both navigate one
/// month at a time and must agree on what a month looks like. It takes two closures
/// rather than a `Binding<MonthKey>`: stepping a month is
/// `MonthKey.previous`/`.next` — the only arithmetic that rolls a year over
/// correctly — and a binding would invite a caller to assign
/// `MonthKey(year:month:)` by hand, which clamps instead of rolling.
struct BudgetMonthStepper: View {

    private let title: String
    private let onPrevious: () -> Void
    private let onNext: () -> Void

    init(title: String, onPrevious: @escaping () -> Void, onNext: @escaping () -> Void) {
        self.title = title
        self.onPrevious = onPrevious
        self.onNext = onNext
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            stepButton(pointsBackward: true, label: "Previous month", action: onPrevious)

            Text(title)
                .font(Typography.titleM)
                .foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            stepButton(pointsBackward: false, label: "Next month", action: onNext)
        }
    }

    /// One arrow.
    ///
    /// The backward arrow is the forward one turned half a turn, rather than
    /// `chevron.left`: `IconCatalog`'s utility allowlist carries `chevron.right`
    /// and not its mirror, and a name off the allowlist is drawn as a question mark
    /// by `IconCatalog.resolved(_:)` — at runtime, with no build error. Rotation
    /// keeps the glyph on the allowlist, and the spoken label is set explicitly so
    /// nothing about the rotation reaches VoiceOver.
    private func stepButton(pointsBackward: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: IconCatalog.resolved("chevron.right"))
                .rotationEffect(.degrees(pointsBackward ? 180 : 0))
        }
        .buttonStyle(QuietButtonStyle(prominence: .tinted))
        .accessibilityLabel(label)
    }
}

/// The budgets tab: every budget that applies to the month on screen, each with a
/// meter showing how much of its limit is gone.
///
/// ## Rows come from the ledger store, progress from the domain layer
/// Both lists come from ``LedgerStore``, which PowerSync keeps current, so an
/// edited limit reaches this screen with no refresh call anywhere.
/// `BudgetProgressCalculator` does every piece of money arithmetic in the layer
/// that has unit tests for it.
///
/// The ledger is the price of showing progress at all: spend against a limit is
/// a fold over transactions, and the calculator needs them to compute one.
struct BudgetListView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var viewModel = BudgetListViewModel()
    @State private var isPresentingEditor = false

    private var budgetSnapshots: [BudgetSnapshot] {
        appEnvironment.ledger.budgets
    }

    private var transactionSnapshots: [TransactionSnapshot] {
        appEnvironment.ledger.transactions
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Budgets")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New") { isPresentingEditor = true }
                    .font(Typography.label)
                    .foregroundStyle(Palette.brand)
            }
        }
        .sheet(isPresented: $isPresentingEditor) {
            BudgetEditorView(environment: appEnvironment, month: viewModel.month)
        }
        // `initial: true` so the first body pass hands the rows over. Assigning
        // equal values is a no-op, so neither of these can loop.
        .onChange(of: budgetSnapshots, initial: true) { _, updated in
            hand(budgets: updated, transactions: transactionSnapshots)
        }
        .onChange(of: transactionSnapshots, initial: true) { _, updated in
            hand(budgets: budgetSnapshots, transactions: updated)
        }
    }

    private func hand(budgets: [BudgetSnapshot], transactions: [TransactionSnapshot]) {
        viewModel.replaceSnapshots(
            budgets: budgets,
            transactions: transactions,
            calendar: appEnvironment.calendar
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage) { viewModel.dismissError() }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, Spacing.s)
            }

            if viewModel.hasNoBudgets {
                emptyState
            } else {
                budgetList
            }
        }
    }

    private var budgetList: some View {
        List {
            SwiftUI.Section {
                BudgetMonthStepper(
                    title: BudgetStyle.monthTitle(viewModel.month, calendar: appEnvironment.calendar),
                    onPrevious: { viewModel.showPreviousMonth() },
                    onNext: { viewModel.showNextMonth() }
                )
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if viewModel.hasNoneThisMonth {
                SwiftUI.Section {
                    noneThisMonthCard
                        .listRowInsets(rowInsets)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                SwiftUI.Section {
                    ForEach(viewModel.entries) { entry in
                        row(for: entry)
                    }
                }
            }

            if !viewModel.dormantBudgets.isEmpty && !viewModel.hasNoneThisMonth {
                SwiftUI.Section {
                    dormantNote
                        .listRowInsets(rowInsets)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            if !viewModel.pausedBudgets.isEmpty {
                SwiftUI.Section {
                    ForEach(viewModel.pausedBudgets) { budget in
                        pausedRow(for: budget)
                    }
                } header: {
                    Text("Paused")
                        .font(Typography.label)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(for entry: BudgetMonthEntry) -> some View {
        NavigationLink {
            BudgetDetailView(budgetID: entry.id, month: viewModel.month)
        } label: {
            BudgetSummaryCard(
                report: entry.report,
                currencyCode: viewModel.displayCurrencyCode,
                balancesHidden: appEnvironment.balancesHidden
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(rowInsets)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        // `allowsFullSwipe: false` so a fast swipe can never reach the destructive
        // action on its own.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Pause") {
                Task { await viewModel.setActive(entry.id, isActive: false, using: appEnvironment.budgetService) }
            }
            .tint(Palette.brand)

            Button("Delete", role: .destructive) {
                Task { await viewModel.delete(entry.id, using: appEnvironment.budgetService) }
            }
        }
    }

    /// A paused budget: its name, what pausing means, and the way back.
    private func pausedRow(for budget: BudgetSnapshot) -> some View {
        SurfaceCard {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(budget.name)
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)
                    Text("Paused. It counts nothing until you resume it.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("Resume") {
                    Task { await viewModel.setActive(budget.id, isActive: true, using: appEnvironment.budgetService) }
                }
                .buttonStyle(QuietButtonStyle(prominence: .tinted))
                .accessibilityLabel("Resume \(budget.name)")
            }
        }
        .listRowInsets(rowInsets)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", role: .destructive) {
                Task { await viewModel.delete(budget.id, using: appEnvironment.budgetService) }
            }
        }
    }

    // MARK: - Explanations

    private var emptyState: some View {
        EmptyStateView(
            symbolName: "target",
            title: "No budgets yet",
            message: "A budget is a set of monthly limits laid over the entries you already record. Nothing is moved or locked away — you just get to see how much room is left.",
            actionTitle: "Create a budget"
        ) {
            isPresentingEditor = true
        }
        .frame(maxHeight: .infinity)
    }

    /// Shown when budgets exist but none covers this month. The fix is to step the
    /// month, so the card says which months the budgets do cover rather than
    /// offering to create another one.
    private var noneThisMonthCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Nothing budgeted for this month")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("You have \(viewModel.runningBudgets.count == 1 ? "one budget" : "\(viewModel.runningBudgets.count) budgets") switched on, and none of them covers this month. Step back or forward to find them, or create one that starts here.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Create a budget") { isPresentingEditor = true }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    /// A quiet count of the budgets that exist outside this month, so a user who
    /// remembers creating four and sees two does not think one was lost.
    private var dormantNote: some View {
        Text(viewModel.dormantBudgets.count == 1
             ? "One other budget doesn't apply to this month."
             : "\(viewModel.dormantBudgets.count) other budgets don't apply to this month.")
            .font(Typography.caption)
            .foregroundStyle(Palette.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(
            top: Spacing.xs,
            leading: Spacing.screenMargin,
            bottom: Spacing.xs,
            trailing: Spacing.screenMargin
        )
    }
}

#Preview {
    NavigationStack { BudgetListView() }
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
