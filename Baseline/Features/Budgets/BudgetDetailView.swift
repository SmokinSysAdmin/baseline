import SwiftUI

/// One budget, month by month: a ring for the whole budget and a row per category
/// limit underneath it.
///
/// ## Why this screen is opened with an id and a month
/// The id, because a navigation destination must never carry a `@Model` object — a
/// budget deleted while this screen is open would leave a dangling managed object
/// behind, and re-reading it traps. The month, because the list the user came from
/// was showing one, and landing on "today" after stepping back to last March would
/// throw away the navigation they had just done.
///
/// ## Why the overlap note is not a warning
/// Two active budgets may both limit the same category, and a single entry then
/// counts in full toward both. That is deliberate — see
/// ``BudgetDetailViewModel/overlapNote`` and the policy documented on
/// `BudgetProgressCalculator`. The note is drawn as a quiet informational card, not
/// as an `ErrorBanner`, because nothing is wrong and there is nothing to fix.
struct BudgetDetailView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: BudgetDetailViewModel
    @State private var isPresentingEditor = false
    @State private var isConfirmingDelete = false

    /// - Parameters:
    ///   - budgetID: The budget to show.
    ///   - month: The month to open on, normally the one the list was showing.
    init(budgetID: UUID, month: MonthKey) {
        _viewModel = State(initialValue: BudgetDetailViewModel(budgetID: budgetID, month: month))
    }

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
        .navigationTitle(viewModel.budgetName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Manage") {
                    Button("Edit budget") { isPresentingEditor = true }
                    Button("Pause budget") { pauseBudget() }
                    Button("Delete budget", role: .destructive) { isConfirmingDelete = true }
                }
                .font(Typography.label)
                .disabled(viewModel.isMissing)
            }
        }
        .sheet(isPresented: $isPresentingEditor) {
            if let budget = viewModel.budget {
                BudgetEditorView(
                    environment: appEnvironment,
                    month: viewModel.month,
                    existing: budget
                )
            }
        }
        // A confirmation rather than a silent swipe, because the screen the user is
        // standing on disappears when this lands. Nothing about their spending is
        // destroyed — a budget is a plan over the ledger — so the copy says so
        // instead of implying data loss.
        .confirmationDialog(
            "Delete this budget?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete budget", role: .destructive) { deleteBudget() }
            Button("Keep it", role: .cancel) { }
        } message: {
            Text("Its limits go with it. Every entry you recorded stays exactly where it is.")
        }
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

    private func deleteBudget() {
        Task {
            if await viewModel.delete(using: appEnvironment.budgetService) {
                dismiss()
            }
        }
    }

    /// A paused budget applies to no month, so this screen would be empty: go
    /// back to the list, where it waits under Paused with a Resume button.
    private func pauseBudget() {
        Task {
            if await viewModel.pause(using: appEnvironment.budgetService) {
                dismiss()
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if viewModel.isMissing {
            EmptyStateView(
                symbolName: "target",
                title: "This budget is gone",
                message: "It was deleted somewhere else. Your entries are untouched — only the plan over them was removed."
            )
            .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage) { viewModel.dismissError() }
                    }

                    BudgetMonthStepper(
                        title: BudgetStyle.monthTitle(viewModel.month, calendar: appEnvironment.calendar),
                        onPrevious: { viewModel.showPreviousMonth() },
                        onNext: { viewModel.showNextMonth() }
                    )

                    if viewModel.isInactiveThisMonth {
                        inactiveCard
                    } else {
                        ringCard

                        if let note = viewModel.overlapNote {
                            overlapCard(note)
                        }

                        linesSection
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
        }
    }

    /// The header: one ring for the budget as a whole, with the three figures that
    /// explain it beside it.
    private var ringCard: some View {
        SurfaceCard {
            HStack(alignment: .center, spacing: Spacing.l) {
                MeterRing(
                    fraction: viewModel.overallFraction,
                    tint: BudgetStyle.tint(for: viewModel.overallState),
                    diameter: 104,
                    centerTitle: BudgetStyle.percentText(viewModel.overallFraction),
                    centerCaption: "of limit"
                )

                VStack(alignment: .leading, spacing: Spacing.s) {
                    figure(label: "Spent", money: viewModel.report?.totalSpent ?? .zero, tone: .neutral)

                    if let limit = viewModel.report?.totalLimit {
                        figure(label: "Limit", money: limit, tone: .muted)
                    }

                    if let remaining = viewModel.report?.totalRemaining {
                        figure(
                            label: BudgetStyle.remainingCaption(for: remaining).capitalized,
                            money: remaining,
                            tone: BudgetStyle.remainingTone(for: remaining)
                        )
                    }
                }
            }
        }
    }

    /// One labelled figure in the header stack. The remaining line is the one that
    /// can be negative, and it is printed **unclamped** so an overspent budget says
    /// by how much rather than flattening to zero.
    private func figure(label: String, money: Money, tone: AmountTone) -> some View {
        VStack(alignment: .leading, spacing: Spacing.hair) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)

            ShieldedAmountLabel(
                text: BudgetStyle.amountText(money, currencyCode: viewModel.displayCurrencyCode),
                isShielded: appEnvironment.balancesHidden,
                tone: tone,
                emphasis: .row
            )
        }
    }

    @ViewBuilder
    private var linesSection: some View {
        if viewModel.rows.isEmpty {
            SurfaceCard {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("No category limits yet")
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)

                    Text("Add a limit for each category you want to watch. A budget with no limits has nothing to measure.")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Edit budget") { isPresentingEditor = true }
                        .buttonStyle(QuietButtonStyle())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SectionHeader(title: "By category", subtitle: "Limit, spend and what's left")

                ForEach(viewModel.rows) { row in
                    BudgetLineRow(
                        line: row.line,
                        currencyCode: viewModel.displayCurrencyCode,
                        balancesHidden: appEnvironment.balancesHidden
                    )
                }
            }
        }
    }

    /// Shown for a month this budget does not cover. Deliberately distinct from
    /// "spent nothing": the calculator returns no report at all for such a month,
    /// and a row of zeroes would read as a real, quiet month.
    private var inactiveCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Not running this month")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("This budget doesn't cover \(BudgetStyle.monthTitle(viewModel.month, calendar: appEnvironment.calendar)), so there is nothing to measure here. Step to a month it does cover, or edit its dates.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func overlapCard(_ note: String) -> some View {
        SurfaceCard {
            HStack(alignment: .top, spacing: Spacing.m) {
                SymbolBadge(symbolName: "info.circle.fill", tint: Palette.brand, size: .small)

                Text(note)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        BudgetDetailView(
            budgetID: UUID(),
            month: MonthKey(year: 2025, month: 3)
        )
    }
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .preferredColorScheme(.dark)
}
