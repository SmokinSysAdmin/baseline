import SwiftUI

/// The account chooser the editor raises as a sheet.
///
/// Structurally the twin of ``CategoryPickerView`` — same row, same search, same
/// callback-instead-of-binding reasoning — and deliberately a separate type rather
/// than one generic picker over `Identifiable`. The two lists differ in what a row
/// says (an account shows whether it is cash or a card; a category shows whether
/// it works in either direction) and in which rule filters them, so a shared
/// generic version would need a configuration object per call site and would read
/// worse than the duplication it removed. The row itself *is* shared.
///
/// ## What it does not show
/// No balances. A balance is opening balance plus the signed sum of an account's
/// transactions — `AccountBalanceCalculator`'s job, fed by two repositories — and
/// computing it for every row of a picker would mean a fetch per row on a screen
/// whose only question is "which account". Privacy mode would also have to be
/// honoured here, and there is nothing to hide if no figure is shown.
struct AccountPickerView: View {

    private let accounts: [AccountSnapshot]
    private let selectedID: UUID?
    private let onSelect: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    init(
        accounts: [AccountSnapshot],
        selectedID: UUID?,
        onSelect: @escaping (UUID) -> Void
    ) {
        self.accounts = accounts
        self.selectedID = selectedID
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            listContent
                .navigationTitle("Account")
                .searchable(text: $searchText, prompt: "Search accounts")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder
    private var listContent: some View {
        if visibleAccounts.isEmpty {
            EmptyStateView(
                symbolName: "banknote.fill",
                title: "No accounts to pick",
                message: "Nothing here matches your search. You can add or restore an account in Settings."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas)
        } else {
            List(visibleAccounts) { account in
                TransactionPickerRow(
                    title: account.name,
                    detail: account.kind.displayName,
                    symbolName: account.symbolName,
                    tint: LedgerStyle.tint(forHex: account.colorHex),
                    isSelected: account.id == selectedID
                ) {
                    onSelect(account.id)
                    dismiss()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.canvas)
        }
    }

    /// Unarchived only, for the same reason the category picker filters again: an
    /// archived account must never be selectable for a new entry, or archiving it
    /// would have achieved nothing.
    private var visibleAccounts: [AccountSnapshot] {
        accounts
            .filter { !$0.isArchived }
            .filter { TransactionPickerSearch.matches($0.name, query: searchText) }
    }
}

#Preview {
    AccountPickerView(
        accounts: [
            AccountSnapshot(name: "Everyday", kind: .cash, symbolName: "banknote.fill", colorHex: "#0F5257"),
            AccountSnapshot(name: "Visa", kind: .card, symbolName: "creditcard.fill")
        ],
        selectedID: nil,
        onSelect: { _ in }
    )
    .preferredColorScheme(.dark)
}
