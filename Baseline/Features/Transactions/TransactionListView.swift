import SwiftUI

/// The ledger: every transaction, grouped by day, newest first.
///
/// ## Where the rows come from
/// Straight from ``LedgerStore``, which PowerSync keeps current. Creating,
/// editing or deleting an entry, here or on another family member's phone,
/// updates this list with no refresh call anywhere.
///
/// Filtering, searching and grouping then happen **in Swift**, in
/// ``TransactionListViewModel``, over `TransactionSnapshot` values.
struct TransactionListView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(AppRouter.self) private var router
    @Environment(TourController.self) private var tour: TourController?

    @State private var viewModel = TransactionListViewModel()
    @State private var isPresentingFilters = false

    /// Newest first.
    private var snapshots: [TransactionSnapshot] {
        appEnvironment.ledger.transactions
    }

    var body: some View {
        // `@Bindable` is how a view derives a binding from an `@Observable`
        // object it does not own — the editor's presentation lives on the shared
        // router, not in this view's state, so a deep link can raise it too.
        @Bindable var router = router

        ZStack(alignment: .bottomTrailing) {
            Palette.canvas.ignoresSafeArea()
            content
            addButton
        }
        .navigationTitle("Ledger")
        .searchable(text: $viewModel.criteria.searchText, prompt: "Search payee or note")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                filterButton
            }
        }
        .sheet(isPresented: $isPresentingFilters) {
            TransactionFilterSheet(
                criteria: $viewModel.criteria,
                accounts: viewModel.accounts,
                categories: viewModel.categories
            )
        }
        .sheet(isPresented: $router.isPresentingTransactionEditor) {
            TransactionEditorView(environment: appEnvironment)
        }
        // `initial: true` so the first body pass hands the rows over.
        // Assigning an equal array is a no-op, so this cannot loop.
        .onChange(of: snapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(updated, calendar: appEnvironment.calendar)
        }
        .task {
            viewModel.loadReferenceData(
                accounts: appEnvironment.accounts,
                categories: appEnvironment.categories
            )
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage) {
                    viewModel.dismissError()
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.s)
            }

            if viewModel.hasNoTransactions {
                emptyLedgerState
            } else if viewModel.hasNoMatches {
                noMatchesState
            } else {
                ledgerList
            }
        }
    }

    private var ledgerList: some View {
        List {
            ForEach(viewModel.sections) { section in
                SwiftUI.Section {
                    ForEach(section.transactions) { snapshot in
                        row(for: snapshot)
                    }
                } header: {
                    DaySectionHeader(
                        day: section.day,
                        net: section.net,
                        currencyCode: viewModel.displayCurrencyCode,
                        balancesHidden: appEnvironment.balancesHidden,
                        calendar: appEnvironment.calendar
                    )
                    .listRowInsets(rowInsets)
                }
            }

            // Keeps the last row clear of the floating button, which otherwise
            // covers it once the list is long enough to scroll to the bottom.
            Color.clear
                .frame(height: Spacing.section)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(for snapshot: TransactionSnapshot) -> some View {
        NavigationLink(value: LedgerRoute.transactionDetail(snapshot.id)) {
            TransactionRow(snapshot: snapshot, balancesHidden: appEnvironment.balancesHidden)
        }
        // The guided tour points at the entry made during it.
        .background {
            if snapshot.id == tour?.createdEntryID {
                Color.clear.tourTarget(.newestEntry)
            }
        }
        .listRowInsets(rowInsets)
        .listRowBackground(Palette.canvas)
        // Separators are hidden because this design separates days, not rows:
        // the day header carries the boundary, and a hairline under every row
        // turns a ledger into a spreadsheet.
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", role: .destructive) {
                Task { await viewModel.delete(snapshot.id, using: appEnvironment.transactionService) }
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

    // MARK: - Empty states

    private var emptyLedgerState: some View {
        EmptyStateView(
            symbolName: "tray",
            title: "Nothing recorded yet",
            message: "Entries you add land here, newest first, with each day's net beside the date.",
            actionTitle: "Add an entry"
        ) {
            router.isPresentingTransactionEditor = true
        }
        .frame(maxHeight: .infinity)
    }

    private var noMatchesState: some View {
        EmptyStateView(
            symbolName: "magnifyingglass",
            title: "No entries match",
            message: "Nothing fits the search and filters you've set. Loosen them, or clear them to see the whole ledger.",
            actionTitle: "Clear filters"
        ) {
            viewModel.clearFilters()
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Controls

    private var filterButton: some View {
        Button {
            isPresentingFilters = true
        } label: {
            Text(viewModel.isFiltered ? "Filters on" : "Filters")
                .font(Typography.label)
                .foregroundStyle(viewModel.isFiltered ? Palette.accent : Palette.brand)
        }
        .accessibilityLabel(viewModel.isFiltered ? "Filters, active" : "Filters")
    }

    /// The one amber control on this screen, floating clear of the list so it is
    /// reachable with a thumb no matter how far the ledger has been scrolled.
    private var addButton: some View {
        Button {
            router.isPresentingTransactionEditor = true
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: IconCatalog.resolved("plus"))
                Text("New entry")
            }
            .font(Typography.label)
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: Spacing.controlHeight)
            .background(Palette.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        // Measured before the padding, so the tour highlights the pill itself.
        .tourTarget(.newEntryButton)
        .padding(.trailing, Spacing.screenMargin)
        .padding(.bottom, Spacing.xl)
        .accessibilityLabel("Add an entry")
    }
}

#Preview {
    NavigationStack { TransactionListView() }
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
