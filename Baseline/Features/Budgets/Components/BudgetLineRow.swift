import SwiftUI

/// Presentation helpers shared by every screen in the Budgets feature.
///
/// ## Why these live here rather than in the design system
/// The same argument `LedgerStyle` makes: `Baseline/DesignSystem` is deliberately
/// domain-free — `MeterBar` takes a `Double` and `AmountLabel` takes a `String`, so
/// the tokens layer never learns what a `BudgetLineState` or a `MonthKey` is.
/// Something still has to bridge the two, and the bridge belongs to the feature
/// that needs it. Keeping it in one `enum` beside the row that uses it most means
/// the list, the detail screen and the editor all colour a budget the same way.
enum BudgetStyle {

    /// The colour a meter is drawn in for a given state: teal while there is room,
    /// amber once the line is close, red once it is past the limit.
    ///
    /// Amber is otherwise reserved for the app's single primary action, and this is
    /// the deliberate exception: "you are nearly out of money in this envelope" is
    /// the one piece of information on a budget screen that has to interrupt
    /// someone scanning it.
    static func tint(for state: BudgetLineState) -> Color {
        switch state {
        case .under: return Palette.brand
        case .nearLimit: return Palette.caution
        case .over: return Palette.negative
        }
    }

    /// The tone a figure tied to `state` is drawn in.
    ///
    /// `.under` maps to `.neutral` rather than `.positive`: almost every line in a
    /// healthy budget is under, and a screen of green leaves nothing for the one
    /// row in trouble to stand out against — the same reasoning
    /// `AccountBalanceStyle.tone(for:)` documents for balances.
    static func tone(for state: BudgetLineState) -> AmountTone {
        switch state {
        case .under: return .neutral
        case .nearLimit: return .caution
        case .over: return .negative
        }
    }

    /// A short plain-language verdict for a state, used as a caption beside a
    /// meter. Written as a statement about the money, never as a scolding.
    static func stateLabel(for state: BudgetLineState) -> String {
        switch state {
        case .under: return "On track"
        case .nearLimit: return "Close to the limit"
        case .over: return "Over the limit"
        }
    }

    /// A budget figure rendered for display.
    ///
    /// Delegates to ``AccountBalanceStyle/text(_:currencyCode:locale:)`` rather
    /// than reaching for `MoneyFormatter` again, because a budget figure is a
    /// *position* and not an event — exactly the distinction that type documents.
    /// A negative remaining therefore keeps its minus sign and a positive one
    /// prints plain, with no spurious `+` in front of it.
    static func amountText(_ money: Money, currencyCode: String, locale: Locale = .current) -> String {
        AccountBalanceStyle.text(money, currencyCode: currencyCode, locale: locale)
    }

    /// The tone a *remaining* figure is drawn in: red once it has gone negative,
    /// neutral otherwise.
    ///
    /// Note what this does not do: it never clamps. A line that is overspent shows
    /// how far past the limit it went, because "how much over am I" is the only
    /// question that figure exists to answer — see `BudgetLine.remaining`.
    static func remainingTone(for remaining: Money) -> AmountTone {
        remaining.isNegative ? .negative : .neutral
    }

    /// `"left"` or `"over"`, so the figure beside it never has to be interpreted
    /// from its sign alone.
    static func remainingCaption(for remaining: Money) -> String {
        remaining.isNegative ? "over" : "left"
    }

    /// A whole-percent label for a fraction in `0...1`, e.g. `0.826` becomes
    /// `"83%"`.
    ///
    /// The `isFinite` guard is defensive rather than reachable:
    /// `Money.fraction(of:)` already returns exactly `0` against a zero limit, so
    /// no caller in this app can hand this a `NaN`. It costs one comparison and
    /// means a future caller doing its own division cannot print `"nan%"` at a
    /// user.
    static func percentText(_ fraction: Double) -> String {
        guard fraction.isFinite else { return "—" }
        return "\(Int((fraction * 100).rounded()))%"
    }

    /// A month rendered as `"March 2025"`.
    ///
    /// Built from the month's own interval rather than from `DateComponents` here,
    /// so the string always agrees with the range the report was computed over.
    /// Falls back to the bare year when the calendar cannot represent the month at
    /// all — a case `MonthKey.dateInterval(calendar:)` documents as unreachable for
    /// the Gregorian calendar, and which must still not produce an empty title.
    static func monthTitle(_ month: MonthKey, calendar: Calendar) -> String {
        guard let start = month.dateInterval(calendar: calendar)?.start else {
            return String(month.year)
        }
        return start.formatted(.dateTime.month(.wide).year())
    }
}

/// One category's line within a budget: what was budgeted, what has been spent,
/// and what is left.
///
/// ## Why the remaining figure is the trailing column
/// The limit and the spend are both context; the number a person opens this screen
/// to read is how much room is left. It is therefore the only figure at row
/// emphasis on the trailing edge, masked through `ShieldedAmountLabel` so privacy
/// mode hides it without the column changing width.
struct BudgetLineRow: View {

    private let line: BudgetLine
    private let currencyCode: String
    private let balancesHidden: Bool

    init(line: BudgetLine, currencyCode: String, balancesHidden: Bool) {
        self.line = line
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.m) {
                SymbolBadge(
                    symbolName: line.symbolName,
                    tint: LedgerStyle.tint(forHex: line.colorHex)
                )

                VStack(alignment: .leading, spacing: Spacing.hair) {
                    Text(line.categoryName)
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)

                    Text(spendSummary)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: Spacing.s)

                VStack(alignment: .trailing, spacing: Spacing.hair) {
                    ShieldedAmountLabel(
                        text: BudgetStyle.amountText(line.remaining, currencyCode: currencyCode),
                        isShielded: balancesHidden,
                        tone: BudgetStyle.remainingTone(for: line.remaining),
                        emphasis: .row
                    )

                    Text(BudgetStyle.remainingCaption(for: line.remaining))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
            }

            MeterBar(fraction: line.fraction, tint: BudgetStyle.tint(for: line.state))
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Spacing.rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityValue)
    }

    /// "$84.20 of $250.00 · 34%" — the two figures that put the meter in context,
    /// on one line so the row stays two lines tall whatever the numbers are.
    private var spendSummary: String {
        let spent = BudgetStyle.amountText(line.spent, currencyCode: currencyCode)
        let limit = BudgetStyle.amountText(line.limit, currencyCode: currencyCode)
        return "\(spent) of \(limit) · \(BudgetStyle.percentText(line.fraction))"
    }

    /// Spoken form, which states the verdict a sighted user reads from the meter's
    /// colour.
    private var accessibilityValue: String {
        "\(BudgetStyle.percentText(line.fraction)) used. \(BudgetStyle.stateLabel(for: line.state))."
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        BudgetLineRow(
            line: BudgetLine(
                categoryID: UUID(),
                categoryName: "Groceries",
                symbolName: "cart.fill",
                colorHex: "#166E74",
                limit: Money(minorUnits: 25_000),
                spent: Money(minorUnits: 8_420),
                remaining: Money(minorUnits: 16_580),
                fraction: 0.3368,
                state: .under
            ),
            currencyCode: "USD",
            balancesHidden: false
        )

        BudgetLineRow(
            line: BudgetLine(
                categoryID: UUID(),
                categoryName: "Transport",
                symbolName: "bus",
                colorHex: "#C8871F",
                limit: Money(minorUnits: 12_000),
                spent: Money(minorUnits: 14_400),
                remaining: Money(minorUnits: -2_400),
                fraction: 1.2,
                state: .over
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
