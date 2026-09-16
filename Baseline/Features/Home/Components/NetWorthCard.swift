import SwiftUI

/// Presentation constants shared by the home screen's cards.
///
/// Sits beside the card that uses most of them, for the same reason `LedgerStyle` sits
/// beside `TransactionRow` and `RecurringStyle` beside `UpcomingRow`: the design system
/// is deliberately domain-free, so the bridge from domain values and domain rules to
/// copy and layout belongs to the feature.
///
/// The strings live here rather than inline in a body so the two places that have to
/// agree — the net-worth card and the month card's footnote — cannot drift into saying
/// contradictory things about what is and is not converted.
enum HomeStyle {

    /// Caption over a single-currency net worth.
    static let netWorthCaption = "Net worth"

    /// Caption over a per-currency list. Named in the caption rather than left to be
    /// inferred from the fact that there are two rows.
    static let mixedNetWorthCaption = "Net worth, by currency"

    /// What the net-worth figure includes, in a single currency.
    ///
    /// States the archived rule out loud. `AccountRepository` keeps an archived
    /// account's balance in every total — it is still the user's money — and a figure
    /// that silently included an account the user has hidden from every other screen is
    /// exactly the kind of quiet discrepancy that makes someone distrust the whole app.
    static let archivedIncludedNote =
        "Accounts you've hidden are counted here — their balance is still your money."

    /// The same note, plus the reason there is no single combined figure.
    static let mixedCurrencyNetWorthNote =
        "Each currency is totalled on its own and nothing is converted, so there is no "
        + "single combined figure. Accounts you've hidden are counted here too."

    /// The sentence added when there is money filed against no account.
    ///
    /// LOAD-BEARING, and the reason ``netWorthDisclosure(hasMixedCurrencies:hasUnassigned:)``
    /// exists. `AccountBalanceCalculator` builds its totals account by account, so an
    /// entry with no account cannot appear in any of them. Those entries are reachable
    /// three ordinary ways — deleting an account while keeping its history, a repeating
    /// item posted without an account, and an entry filed with no account on purpose —
    /// and `CashflowSummaryCalculator` already counts every one of them in the month card
    /// directly below. Saying where they are is what keeps the two cards from looking
    /// like they disagree about how much money exists.
    static let unassignedIncludedNote =
        "Entries filed against no account are listed separately above. They are not part "
        + "of the per-account totals, because there is no account to put them in."

    /// The whole note under the net-worth figure: what is counted, what is not converted,
    /// and where money with no account went.
    ///
    /// Composed here rather than in the card so the wording cannot drift, and assembled
    /// per-case rather than always-on so the card never announces an "Unassigned" line
    /// that is not on screen — a disclosure about something invisible reads as a bug.
    static func netWorthDisclosure(hasMixedCurrencies: Bool, hasUnassigned: Bool) -> String {
        let base = hasMixedCurrencies ? mixedCurrencyNetWorthNote : archivedIncludedNote
        guard hasUnassigned else { return base }
        return base + " " + unassignedIncludedNote
    }

    /// The leading label on an unassigned line.
    static let unassignedRowLabel = "Unassigned"

    /// The footnote under the month card in a mixed-currency ledger.
    ///
    /// LOAD-BEARING. `HomeViewModel.displayCurrencyCode` picks the ledger's *leading*
    /// currency and `CashflowSummaryCalculator` folds every entry in the window whatever
    /// it is denominated in, so with two currencies in play the month's figures are a sum
    /// of unlike units printed in one currency's symbol. Phase 1 has no exchange rate to
    /// do better with; what it can do is refuse to imply a conversion happened.
    static let mixedCurrencyMonthNote =
        "You record in more than one currency. These totals add every entry together "
        + "without converting, so read them as a rough shape rather than an exact figure."

    /// Width of one account tile on the stripe.
    ///
    /// Fixed rather than proportional: a tile that sized itself to its content would
    /// make the row of balances ragged, and the whole point of the stripe is that the
    /// figures line up as the eye moves across it.
    static let accountTileWidth: CGFloat = 150
}

/// What the user is worth, per currency.
///
/// ## Why this is not the accounts screen's totals card
/// `AccountListView` has a card with a similar shape, and this is deliberately a
/// separate component rather than a shared one. Its copy is different in two ways that
/// matter: it says "Net worth" rather than "Held in total" — a summary claim, not a
/// list header — and it states that hidden accounts are included, which the accounts
/// screen does not need to say because it is showing them a few rows further down.
/// Sharing one card would mean one of the two screens carrying the other's wording.
///
/// ## Never one combined number
/// `HomeViewModel.currencyTotals` is keyed by ISO 4217 code because Phase 1 performs no
/// foreign-exchange conversion. With two currencies in play this card prints one row per
/// currency and no grand total, because a grand total would be the one figure on the
/// screen that is not any amount of money the user actually has.
///
/// ## Nothing is silently left out either
/// `currencyTotals` is folded account by account, so an entry filed against no account
/// cannot appear in it. Rather than let "Net worth" quietly mean "net worth of the money
/// that happens to have an account", that money is handed over as `unassignedTotals` and
/// drawn on its own lines below a hairline, with the note saying so.
struct NetWorthCard: View {

    private let totals: [CurrencyTotal]
    private let unassignedTotals: [CurrencyTotal]
    private let fallbackCurrencyCode: String
    private let hasMixedCurrencies: Bool
    private let balancesHidden: Bool

    /// - Parameters:
    ///   - totals: One entry per currency, already in code order.
    ///   - unassignedTotals: Money filed against no account, one entry per currency, in
    ///     code order and already stripped of currencies that net to zero. Separate from
    ///     `totals` rather than merged into it because `AccountBalanceCalculator` cannot
    ///     produce these — its totals are built account by account — and because showing
    ///     them inside a per-account figure would be a different claim from the true one.
    ///     Empty is the ordinary case and draws nothing.
    ///   - fallbackCurrencyCode: What to print a zero in when `totals` is empty — a
    ///     ledger with entries but no accounts yet, which is reachable because the home
    ///     screen's first-run branch only triggers when *everything* is empty.
    ///   - hasMixedCurrencies: Passed in rather than derived from `totals.count` so this
    ///     card and the month card below it are answering the same question from the
    ///     same source.
    ///   - balancesHidden: Privacy mode, passed in rather than read from
    ///     `AppEnvironment` so the card previews from plain values.
    init(
        totals: [CurrencyTotal],
        unassignedTotals: [CurrencyTotal] = [],
        fallbackCurrencyCode: String,
        hasMixedCurrencies: Bool,
        balancesHidden: Bool
    ) {
        self.totals = totals
        self.unassignedTotals = unassignedTotals
        self.fallbackCurrencyCode = fallbackCurrencyCode
        self.hasMixedCurrencies = hasMixedCurrencies
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(hasMixedCurrencies ? HomeStyle.mixedNetWorthCaption : HomeStyle.netWorthCaption)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                if hasMixedCurrencies {
                    ForEach(totals) { entry in
                        currencyRow(entry)
                    }
                } else {
                    headlineAmount
                }

                unassignedLines

                disclosure
            }
        }
    }

    // MARK: - Pieces

    /// The single-currency case: one hero figure, no currency code beside it, because
    /// there is nothing for it to be distinguished from.
    private var headlineAmount: some View {
        ShieldedAmountLabel(
            text: AccountBalanceStyle.text(headline.total, currencyCode: headline.currencyCode),
            isShielded: balancesHidden,
            tone: AccountBalanceStyle.tone(for: headline.total),
            emphasis: .display
        )
    }

    /// One currency's line: the code leading, the figure trailing.
    ///
    /// `.row` emphasis rather than `.display`: in the mixed case no single line is the
    /// headline, and three display-sized figures stacked on one card read as three
    /// competing answers to the same question.
    private func currencyRow(_ entry: CurrencyTotal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(entry.currencyCode)
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            Spacer(minLength: Spacing.s)

            ShieldedAmountLabel(
                text: AccountBalanceStyle.text(entry.total, currencyCode: entry.currencyCode),
                isShielded: balancesHidden,
                tone: AccountBalanceStyle.tone(for: entry.total),
                emphasis: .row
            )
        }
    }

    /// Money with no account to belong to, below a hairline.
    ///
    /// The hairline is doing real work: these figures sit on the same card as the totals
    /// but are deliberately *not* part of them, and two stacks of amounts with nothing
    /// between them read as one column that adds up. Drawn only when there is something
    /// to draw — a permanent "Unassigned 0" row on every user's dashboard would be a
    /// standing invitation to worry about a problem they do not have.
    @ViewBuilder
    private var unassignedLines: some View {
        if !unassignedTotals.isEmpty {
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: Spacing.hairlineWidth)

            ForEach(unassignedTotals) { entry in
                unassignedRow(entry)
            }
        }
    }

    /// One unassigned line, shaped like ``currencyRow(_:)`` so the eye reads the two as
    /// the same kind of fact stated about different money.
    private func unassignedRow(_ entry: CurrencyTotal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(unassignedLabel(for: entry))
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)

            Spacer(minLength: Spacing.s)

            ShieldedAmountLabel(
                text: AccountBalanceStyle.text(entry.total, currencyCode: entry.currencyCode),
                isShielded: balancesHidden,
                tone: AccountBalanceStyle.tone(for: entry.total),
                emphasis: .row
            )
        }
    }

    /// `"Unassigned"`, or `"Unassigned · EUR"` once there is more than one currency
    /// anywhere on the card.
    ///
    /// Derived from every code on the card rather than from `hasMixedCurrencies`: that
    /// flag is computed from account balances only, so a lone unassigned EUR entry in an
    /// otherwise-USD ledger leaves it `false` while still putting two currencies in front
    /// of the reader. An unlabelled second currency under a "Net worth" heading is exactly
    /// the kind of figure someone would add to the one above it.
    private func unassignedLabel(for entry: CurrencyTotal) -> String {
        guard showsCurrencyCodes else { return HomeStyle.unassignedRowLabel }
        return "\(HomeStyle.unassignedRowLabel) · \(entry.currencyCode)"
    }

    private var showsCurrencyCodes: Bool {
        Set(totals.map(\.currencyCode) + unassignedTotals.map(\.currencyCode)).count > 1
    }

    /// What the figure above includes, always shown.
    ///
    /// `.fixedSize(horizontal: false, vertical: true)` because a sentence inside a card
    /// inside a `ScrollView` will otherwise be truncated to one line rather than
    /// wrapping — the vertical axis is unbounded, so SwiftUI has no reason to grow the
    /// text unless it is told the height is the flexible dimension.
    private var disclosure: some View {
        Text(
            HomeStyle.netWorthDisclosure(
                hasMixedCurrencies: hasMixedCurrencies,
                hasUnassigned: !unassignedTotals.isEmpty
            )
        )
            .font(Typography.caption)
            .foregroundStyle(Palette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The one total to print, or a zero in the screen's display currency.
    ///
    /// Zero rather than an empty card: a user who has recorded entries but never added
    /// an account should see a net worth of nothing, which is true, instead of a gap
    /// that reads as a figure that failed to load.
    private var headline: CurrencyTotal {
        totals.first ?? CurrencyTotal(currencyCode: fallbackCurrencyCode, total: .zero)
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        NetWorthCard(
            totals: [CurrencyTotal(currencyCode: "USD", total: Money(minorUnits: 1_284_015))],
            fallbackCurrencyCode: "USD",
            hasMixedCurrencies: false,
            balancesHidden: false
        )

        NetWorthCard(
            totals: [
                CurrencyTotal(currencyCode: "EUR", total: Money(minorUnits: 62_000)),
                CurrencyTotal(currencyCode: "USD", total: Money(minorUnits: -18_450))
            ],
            fallbackCurrencyCode: "USD",
            hasMixedCurrencies: true,
            balancesHidden: false
        )

        // One currency in the accounts, a second one loose: the case that makes the
        // unassigned line carry its own code.
        NetWorthCard(
            totals: [CurrencyTotal(currencyCode: "USD", total: Money(minorUnits: 1_284_015))],
            unassignedTotals: [CurrencyTotal(currencyCode: "EUR", total: Money(minorUnits: -4_250))],
            fallbackCurrencyCode: "USD",
            hasMixedCurrencies: false,
            balancesHidden: false
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
