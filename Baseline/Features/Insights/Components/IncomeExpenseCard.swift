import SwiftUI

/// Presentation helpers shared by the insights screens.
///
/// Sits next to the card that uses them most, for the same reason `LedgerStyle` sits
/// beside `TransactionRow`: the design system is domain-free, so the bridge from
/// `Money`/`CashflowSummary` to text and tone belongs to the feature.
enum InsightsStyle {

    /// A magnitude rendered plain — no sign, because the label above it already says
    /// whether the figure is money in or money out.
    static func plainText(_ money: Money, currencyCode: String, locale: Locale = .current) -> String {
        MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .none)
            .string(for: money.magnitude, kind: .income)
    }

    /// A signed figure — a net — rendered with its sign recovered from the
    /// arithmetic, which is `LedgerStyle.netText(_:currencyCode:)`'s job.
    static func netText(_ net: Money, currencyCode: String, locale: Locale = .current) -> String {
        LedgerStyle.netText(net, currencyCode: currencyCode, locale: locale)
    }

    /// The savings rate as a whole percent, or `nil` when there is no rate to show.
    ///
    /// ## The distinction this function exists to preserve
    /// `CashflowSummary.savingsRate` is `nil` exactly when income was zero, and that
    /// is **not** a rate of zero. "I earned nothing this period" and "I earned money
    /// and saved none of it" are materially different financial statements, and a
    /// screen that printed `0%` for both would be telling one of those users something
    /// false. So `nil` is passed through here and the card renders an explicit
    /// not-applicable dash for it.
    static func savingsRateText(_ rate: Double?) -> String? {
        guard let rate, rate.isFinite else { return nil }
        return "\(Int((rate * 100).rounded()))%"
    }

    /// The tone a savings rate is drawn in: teal once any of it is being kept, red
    /// once spending has outrun income, neutral at exactly break-even.
    static func savingsRateTone(_ rate: Double?) -> AmountTone {
        guard let rate, rate.isFinite else { return .muted }
        if rate > 0 { return .positive }
        return rate < 0 ? .negative : .neutral
    }
}

/// The window's headline figures: money in, money out, what is left of the two, and
/// the share of income that survived.
///
/// ## Why the savings rate can read as a dash
/// A period with no income has no savings rate — see
/// ``InsightsStyle/savingsRateText(_:)``. The dash is drawn with a sentence under it
/// saying why, rather than being left to look like a value that failed to load.
struct IncomeExpenseCard: View {

    private let summary: CashflowSummary
    private let currencyCode: String
    private let balancesHidden: Bool

    init(summary: CashflowSummary, currencyCode: String, balancesHidden: Bool) {
        self.summary = summary
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                netRow

                Divider().overlay(Palette.hairline)

                HStack(alignment: .top, spacing: Spacing.l) {
                    figure(
                        label: "Money in",
                        text: InsightsStyle.plainText(summary.income, currencyCode: currencyCode),
                        tone: .positive
                    )

                    figure(
                        label: "Money out",
                        text: InsightsStyle.plainText(summary.expenses, currencyCode: currencyCode),
                        tone: .negative
                    )
                }

                savingsRow
            }
        }
    }

    // MARK: - Pieces

    private var netRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(summary.net.isNegative ? "Spent more than came in" : "Kept this period")
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)

            ShieldedAmountLabel(
                text: InsightsStyle.netText(summary.net, currencyCode: currencyCode),
                isShielded: balancesHidden,
                tone: LedgerStyle.netTone(for: summary.net),
                emphasis: .display
            )
        }
    }

    private func figure(label: String, text: String, tone: AmountTone) -> some View {
        VStack(alignment: .leading, spacing: Spacing.hair) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)

            ShieldedAmountLabel(
                text: text,
                isShielded: balancesHidden,
                tone: tone,
                emphasis: .row
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The savings rate, or an explicit not-applicable dash.
    ///
    /// The dash is an en dash rather than a hyphen or a `0%`, and it is followed by a
    /// sentence: a bare symbol where a number belongs reads as a bug, and the whole
    /// point of this branch is to be legible as "there is no rate here".
    ///
    /// The rate goes through ``ShieldedAmountLabel`` like every other figure in this
    /// card. A plain `AmountLabel` used to sit here, and it leaked: this card renders
    /// on Home, the one screen with the quick "Hide balances" switch in the toolbar,
    /// so tapping it masked every amount and left "Share of income kept: 41%" — a
    /// figure that describes the same money — sitting in the open. The dash branch
    /// stays unshielded on purpose: it is a statement that there is no value, not a
    /// value.
    @ViewBuilder
    private var savingsRow: some View {
        if let rateText = InsightsStyle.savingsRateText(summary.savingsRate) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text("Share of income kept")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                Spacer(minLength: Spacing.s)

                ShieldedAmountLabel(
                    text: rateText,
                    isShielded: balancesHidden,
                    tone: InsightsStyle.savingsRateTone(summary.savingsRate),
                    emphasis: .row
                )
            }
        } else {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    Text("Share of income kept")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)

                    Spacer(minLength: Spacing.s)

                    AmountLabel(text: "–", tone: .muted, emphasis: .row)
                }

                Text("No income in this period, so there's no share to work out.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Share of income kept: not applicable. No income in this period.")
        }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        IncomeExpenseCard(
            summary: CashflowSummary(
                income: Money(minorUnits: 412_000),
                expenses: Money(minorUnits: 268_450),
                net: Money(minorUnits: 143_550),
                savingsRate: 0.3484
            ),
            currencyCode: "USD",
            balancesHidden: false
        )

        // The no-income case: a period with spending only. `savingsRate` is `nil`,
        // never `0`, and the card must say so in words.
        IncomeExpenseCard(
            summary: CashflowSummary(
                income: .zero,
                expenses: Money(minorUnits: 32_100),
                net: Money(minorUnits: -32_100),
                savingsRate: nil
            ),
            currencyCode: "USD",
            balancesHidden: false
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
