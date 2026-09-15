import SwiftData
import SwiftUI

/// Which sheet the accounts screen currently has up.
///
/// One enum driving one `.sheet(item:)` rather than three `Bool`s driving three
/// sheet modifiers on the same view: stacked sheet modifiers on a single view are
/// a long-standing source of "the second one silently never appears", and an
/// enum also makes the illegal states unrepresentable — the editor cannot be open
/// for one account while the delete sheet is open for another.
private enum AccountSheetRoute: Identifiable {
    case newAccount
    case edit(AccountSnapshot)
    case confirmDelete(AccountSnapshot)

    var id: String {
        switch self {
        case .newAccount: return "new"
        case .edit(let account): return "edit-\(account.id.uuidString)"
        case .confirmDelete(let account): return "delete-\(account.id.uuidString)"
        }
    }
}

/// Every account, with its balance, under a header that totals them by currency.
///
/// ## Rows come from `@Query`, balances from the domain layer
/// Both `@Query`s are the simplest SwiftData offers — a sort on a stored
/// primitive, no `#Predicate` (banned project-wide), no relationship traversal —
/// and both are re-run automatically whenever `AccountService` or any other
/// service saves on the same `mainContext`. So archiving, editing or deleting
/// updates this screen with no refresh call anywhere. The records are mapped to
/// snapshots immediately so nothing below this file holds a `@Model` object, and
/// ``AccountListViewModel`` folds the ledger into balances in Swift.
///
/// The transactions query is the price of showing a balance at all: a balance is
/// an opening balance plus the signed sum of an account's transactions, and
/// `AccountBalanceCalculator` needs the ledger to compute one.
///
/// ## Archive is the primary destructive action
/// The trailing swipe offers Archive first and Delete second, and Delete only
/// opens ``AccountDeleteSheet`` — it never deletes on the swipe itself. Archiving
/// is reversible and keeps every total intact; deleting is the only operation on
/// this screen that can destroy transactions.
struct AccountListView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    /// The user's own ordering, exactly as `SwiftDataAccountRepository` sorts.
    @Query(sort: \AccountRecord.sortIndex, order: .forward)
    private var accountRecords: [AccountRecord]

    /// The whole ledger, for balances. Sorted newest-first only so the order is
    /// deterministic; the fold does not care.
    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var transactionRecords: [TransactionRecord]

    @State private var viewModel = AccountListViewModel()
    @State private var sheetRoute: AccountSheetRoute?

    private var accountSnapshots: [AccountSnapshot] {
        AccountMapper.snapshots(from: accountRecords)
    }

    private var transactionSnapshots: [TransactionSnapshot] {
        TransactionMapper.snapshots(from: transactionRecords)
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New") { sheetRoute = .newAccount }
                    .font(Typography.label)
                    .foregroundStyle(Palette.brand)
            }
        }
        .sheet(item: $sheetRoute) { route in
            sheet(for: route)
        }
        // `initial: true` so the first body pass hands the rows over; assigning
        // equal arrays is a no-op, so this cannot loop.
        .onChange(of: accountSnapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(accounts: updated, transactions: transactionSnapshots)
        }
        .onChange(of: transactionSnapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(accounts: accountSnapshots, transactions: updated)
        }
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

            if viewModel.hasNoAccounts {
                EmptyStateView(
                    symbolName: "banknote.fill",
                    title: "No accounts yet",
                    message: "Add the wallet, bank account or card you spend from, and every entry you record can be filed against it.",
                    actionTitle: "Add an account"
                ) {
                    sheetRoute = .newAccount
                }
                .frame(maxHeight: .infinity)
            } else {
                accountList
            }
        }
    }

    private var accountList: some View {
        List {
            SwiftUI.Section {
                totalsCard
                    .listRowInsets(rowInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            SwiftUI.Section {
                ForEach(viewModel.activeAccounts) { account in
                    row(for: account)
                }
            } header: {
                SectionHeader(title: "Open")
                    .listRowInsets(rowInsets)
            }

            if !viewModel.archivedAccounts.isEmpty {
                archivedGroup
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    /// The hidden accounts, collapsed until asked for.
    private var archivedGroup: some View {
        SwiftUI.Section {
            if viewModel.isShowingArchived {
                ForEach(viewModel.archivedAccounts) { account in
                    row(for: account)
                }
            }
        } header: {
            SectionHeader(
                title: "Hidden",
                subtitle: "\(viewModel.archivedAccounts.count) kept for their history",
                trailingTitle: viewModel.isShowingArchived ? "Collapse" : "Show"
            ) {
                viewModel.isShowingArchived.toggle()
            }
            .listRowInsets(rowInsets)
        }
    }

    /// Per-currency totals. Each currency gets its own line because there is no
    /// exchange rate in Phase 1 to fold them together with — see
    /// ``AccountListViewModel/currencyTotals``.
    private var totalsCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(viewModel.currencyTotals.count > 1 ? "Held, by currency" : "Held in total")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                ForEach(viewModel.currencyTotals) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                        Text(entry.currencyCode)
                            .font(Typography.label)
                            .foregroundStyle(Palette.textSecondary)

                        Spacer(minLength: Spacing.s)

                        ShieldedAmountLabel(
                            text: AccountBalanceStyle.text(
                                entry.total,
                                currencyCode: entry.currencyCode
                            ),
                            isShielded: appEnvironment.balancesHidden,
                            tone: AccountBalanceStyle.tone(for: entry.total),
                            emphasis: viewModel.currencyTotals.count > 1 ? .row : .display
                        )
                    }
                }

                if viewModel.currencyTotals.count > 1 {
                    Text("Each currency is totalled on its own. Nothing here is converted, so there is no single combined figure.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Rows

    private func row(for account: AccountSnapshot) -> some View {
        NavigationLink {
            AccountDetailView(accountID: account.id)
        } label: {
            AccountRow(
                account: account,
                balance: viewModel.balance(for: account.id),
                balancesHidden: appEnvironment.balancesHidden
            )
        }
        .listRowInsets(rowInsets)
        .listRowBackground(Palette.canvas)
        .listRowSeparator(.hidden)
        // `allowsFullSwipe: false` so a fast swipe can never trigger the
        // destructive action by itself.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if account.isArchived {
                Button("Restore") {
                    viewModel.unarchive(account.id, using: appEnvironment.accountService)
                }
                .tint(Palette.brand)
            } else {
                Button("Archive") {
                    viewModel.archive(account.id, using: appEnvironment.accountService)
                }
                .tint(Palette.brand)
            }

            // Opens the sheet; it never deletes here. The strategy has to be
            // chosen before anything is destroyed.
            Button("Delete", role: .destructive) {
                sheetRoute = .confirmDelete(account)
            }
        }
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(
            top: Spacing.xs,
            leading: Spacing.screenMargin,
            bottom: Spacing.xs,
            trailing: Spacing.screenMargin
        )
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheet(for route: AccountSheetRoute) -> some View {
        switch route {
        case .newAccount:
            AccountEditorView(environment: appEnvironment)

        case .edit(let account):
            AccountEditorView(environment: appEnvironment, existing: account)

        case .confirmDelete(let account):
            AccountDeleteSheet(
                account: account,
                affectedTransactionCount: viewModel.transactionCount(for: account.id),
                reassignmentTargets: viewModel.reassignmentTargets(excluding: account.id),
                onArchiveInstead: {
                    viewModel.archive(account.id, using: appEnvironment.accountService)
                },
                onDelete: { strategy in
                    viewModel.delete(
                        account.id,
                        strategy: strategy,
                        using: appEnvironment.accountService
                    )
                }
            )
        }
    }
}

#Preview {
    NavigationStack { AccountListView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
