import SwiftUI

/// One account, read-only: what is in it, what kind it is, what it is
/// denominated in, and the way into its entries.
///
/// ## Why it resolves an id instead of receiving a snapshot
/// The same rule the whole app follows for pushed screens (see `AppRoutes.swift`
/// and `TransactionDetailView`): a navigation destination outlives the row that
/// pushed it, so by the time this view is built the account may already have been
/// archived, edited or deleted somewhere else. Resolving the id through
/// ``AccountRepository`` on appearance makes that an ordinary screen with a
/// sentence on it rather than a stale value.
///
/// ## Why "See every entry" hands off to the router
/// The ledger lives in another tab with its own navigation stack, and
/// `LedgerRoute.accountLedger(_:)` only means anything inside *that* stack —
/// pushing it from the settings stack would resolve to nothing. `AppRouter.open`
/// already has the one correct implementation of "show me this account's
/// entries": `DeepLink.account(id)` selects the Ledger tab and installs
/// `[.accountLedger(id)]` as its path. Using it here means this button, a future
/// widget and a `baseline://` URL all land in exactly the same place.
struct AccountDetailView: View {

    private let accountID: UUID

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    /// The resolved account, or `nil` before the first load and after it is gone.
    @State private var account: AccountSnapshot?

    /// The account's balance, folded from the ledger at load time.
    @State private var balance: Money = .zero

    /// How many entries are filed against it, shown as a fact and as the reason
    /// the ledger link is worth tapping.
    @State private var entryCount = 0

    /// Set once a load has established there is nothing to show. Separate from
    /// `account == nil` so the first frame reads as loading rather than flashing
    /// the deleted state.
    @State private var isResolved = false

    @State private var errorMessage: String?
    @State private var isPresentingEditor = false

    init(accountID: UUID) {
        self.accountID = accountID
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle(account?.name ?? "Account")
        // Re-resolved whenever the ledger changes, here or on another phone.
        .onChange(of: appEnvironment.ledger.accounts, initial: true) { load() }
        .onChange(of: appEnvironment.ledger.transactions) { load() }
        .sheet(isPresented: $isPresentingEditor) {
            if let account {
                AccountEditorView(environment: appEnvironment, existing: account)
            }
        }
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 0) {
            // Above both branches: a load that *failed* has no summary to hang a
            // banner on, and that is exactly when the user needs telling.
            if let errorMessage {
                ErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.s)
            }

            resolvedContent
        }
    }

    @ViewBuilder
    private var resolvedContent: some View {
        if let account {
            summary(for: account)
        } else if isResolved {
            EmptyStateView(
                symbolName: "tray",
                title: "This account isn't here",
                message: errorMessage == nil
                    ? "It was deleted, so there's nothing left to show."
                    : "It couldn't be loaded just now. Go back and open it again.",
                actionTitle: "Back to accounts"
            ) {
                dismiss()
            }
            .frame(maxHeight: .infinity)
        } else {
            ProgressView()
                .tint(Palette.brand)
                .frame(maxHeight: .infinity)
        }
    }

    private func summary(for account: AccountSnapshot) -> some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                balanceCard(for: account)
                factsCard(for: account)
                actions
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
        }
    }

    private func balanceCard(for account: AccountSnapshot) -> some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    SymbolBadge(
                        symbolName: account.symbolName,
                        tint: LedgerStyle.tint(forHex: account.colorHex),
                        size: .large
                    )

                    VStack(alignment: .leading, spacing: Spacing.hair) {
                        Text(account.name)
                            .font(Typography.titleL)
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(2)

                        Text(account.isArchived ? "Hidden from pickers" : "In use")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                ShieldedAmountLabel(
                    text: AccountBalanceStyle.text(balance, currencyCode: account.currencyCode),
                    isShielded: appEnvironment.balancesHidden,
                    tone: AccountBalanceStyle.tone(for: balance),
                    emphasis: .display
                )

                Text("Opening balance plus every entry filed here. Nothing is stored as a running total, so this figure is always recomputed.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func factsCard(for account: AccountSnapshot) -> some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                fact("Kind", account.kind.displayName)
                fact("Currency", account.currencyCode)
                fact(
                    "Opening balance",
                    AccountBalanceStyle.text(
                        account.openingBalance,
                        currencyCode: account.currencyCode
                    )
                )
                fact("Entries", "\(entryCount)")
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(label)
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            Spacer(minLength: Spacing.s)

            Text(value)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        VStack(spacing: Spacing.m) {
            Button("See every entry") { openLedger() }
                .buttonStyle(PrimaryButtonStyle())

            Button("Edit account") { isPresentingEditor = true }
                .buttonStyle(QuietButtonStyle())
        }
    }

    // MARK: - Data

    /// Re-resolves the account and re-folds its balance from the ledger store.
    private func load() {
        do {
            let resolved = try appEnvironment.accounts.byID(accountID)
            let ledger = try appEnvironment.transactions.all()
            account = resolved
            entryCount = ledger.filter { $0.accountID == accountID }.count
            balance = resolved.map {
                AccountBalanceCalculator().balance(of: $0, transactions: ledger)
            } ?? .zero
            errorMessage = nil
        } catch {
            account = nil
            balance = .zero
            entryCount = 0
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = "Couldn't load this account. Please try again."
            }
        }
        isResolved = true
    }

    /// Switches to the Ledger tab with this account's entries showing.
    private func openLedger() {
        router.open(.account(accountID))
    }
}

#Preview {
    NavigationStack {
        AccountDetailView(accountID: PreviewSupport.everydayAccountID)
    }
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .preferredColorScheme(.dark)
}
