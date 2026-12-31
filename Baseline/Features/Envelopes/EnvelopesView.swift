import SwiftUI

/// The Envelopes tab: each spending category's envelope, what there is to
/// spend in it right now, and "Left to put in envelopes". Mirrors the
/// website's Envelopes page; balances come from ``EnvelopeCalculator``, fed
/// live from the ledger store, so changes from another phone or the website
/// show up here on their own.
struct EnvelopesView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(AppRouter.self) private var router

    @State private var isEnteringAmounts = false

    private var ledger: LedgerStore { appEnvironment.ledger }

    var body: some View {
        let envelopes = EnvelopeCalculator.envelopes(
            categories: ledger.categories, entries: ledger.envelopeEntries,
            transactions: ledger.transactions, calendar: appEnvironment.calendar
        )
        let currency = EnvelopeCalculator.householdCurrency(ledger.accounts)

        ZStack {
            Palette.canvas.ignoresSafeArea()
            if envelopes.isEmpty {
                EmptyStateView(
                    symbolName: "target",
                    title: "No spending categories yet",
                    message: "Each spending category is an envelope. Add categories in Settings."
                )
            } else {
                list(envelopes, currency: currency)
            }
        }
        .navigationTitle("Envelopes")
        .toolbar {
            if !envelopes.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Enter amounts") { isEnteringAmounts = true }
                        .font(Typography.label)
                        .foregroundStyle(Palette.brand)
                }
            }
        }
        .sheet(isPresented: $isEnteringAmounts) {
            EnterEnvelopeAmountsView(envelopes: envelopes, currencyCode: currency)
        }
    }

    private func list(_ envelopes: [Envelope], currency: String) -> some View {
        let unreconciled = ledger.transactions.filter { !$0.isReconciled }.count
        let worth = EnvelopeCalculator.netWorth(in: currency, accounts: ledger.accounts, transactions: ledger.transactions)
        let hasAmounts = envelopes.contains { $0.available != nil }

        return List {
            SwiftUI.Section {
                totalCard(EnvelopeCalculator.total(envelopes), currency: currency, unreconciled: unreconciled)
                    .listRowInsets(rowInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if hasAmounts {
                    LeftToAssignCard(
                        amount: EnvelopeCalculator.leftToAssign(netWorth: worth, envelopes: envelopes),
                        currencyCode: currency,
                        balancesHidden: appEnvironment.balancesHidden,
                        detailed: true
                    )
                    .listRowInsets(rowInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            SwiftUI.Section {
                ForEach(envelopes) { envelope in
                    NavigationLink {
                        EnvelopeDetailView(categoryID: envelope.id)
                    } label: {
                        row(envelope, currency: currency)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func totalCard(_ total: Int, currency: String, unreconciled: Int) -> some View {
        SurfaceCard(accented: true) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("To spend right now, across your envelopes")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                ShieldedAmountLabel(
                    text: EnvelopeStyle.text(total, currencyCode: currency),
                    isShielded: appEnvironment.balancesHidden,
                    tone: EnvelopeStyle.tone(total)
                )
                Text("Money stays in an envelope from month to month. Spending comes out once its line is reconciled.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if unreconciled > 0 {
                    Button {
                        router.showUnreconciledLines()
                    } label: {
                        Text("\(unreconciled) \(unreconciled == 1 ? "line is" : "lines are") waiting to be reconciled")
                            .font(Typography.label)
                            .foregroundStyle(Palette.brand)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ envelope: Envelope, currency: String) -> some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(symbolName: envelope.category.symbolName, tint: EnvelopeStyle.tint(envelope.category))
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(envelope.category.name)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                Text(EnvelopeStyle.summary(envelope, currencyCode: currency, calendar: appEnvironment.calendar))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(2)
            }
            Spacer(minLength: Spacing.s)
            if let available = envelope.available {
                ShieldedAmountLabel(
                    text: EnvelopeStyle.text(available, currencyCode: currency),
                    isShielded: appEnvironment.balancesHidden,
                    tone: EnvelopeStyle.tone(available),
                    emphasis: .row
                )
            } else {
                Text("—").foregroundStyle(Palette.textTertiary)
            }
        }
        .padding(.vertical, Spacing.xs)
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: Spacing.s, leading: Spacing.screenMargin, bottom: Spacing.s, trailing: Spacing.screenMargin)
    }
}
