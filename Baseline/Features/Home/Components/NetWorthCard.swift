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
struct NetWorthCard: View {

    private let totals: [CurrencyTotal]
    private let fallbackCurrencyCode: String
    private let hasMixedCurrencies: Bool
    private let balancesHidden: Bool

    /// - Parameters:
    ///   - totals: One entry per currency, already in code order.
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
        fallbackCurrencyCode: String,
        hasMixedCurrencies: Bool,
        balancesHidden: Bool
    ) {
        self.totals = totals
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

    /// What the figure above includes, always shown.
    ///
    /// `.fixedSize(horizontal: false, vertical: true)` because a sentence inside a card
    /// inside a `ScrollView` will otherwise be truncated to one line rather than
    /// wrapping — the vertical axis is unbounded, so SwiftUI has no reason to grow the
    /// text unless it is told the height is the flexible dimension.
    private var disclosure: some View {
        Text(hasMixedCurrencies ? HomeStyle.mixedCurrencyNetWorthNote : HomeStyle.archivedIncludedNote)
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
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
