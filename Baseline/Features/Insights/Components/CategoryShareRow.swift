import SwiftUI

/// One category's share of a period's spending: the category, a meter for its share,
/// and the amount it accounts for.
///
/// ## Why the meter is the share and not the spend
/// Every row's meter is drawn against the same denominator — the period's total — so
/// the bars are comparable to each other at a glance. `CategorySlice.share` is already
/// that fraction, computed with the same exact integer arithmetic as the amount beside
/// it, so nothing here divides anything.
///
/// ## The uncategorised slice
/// `CategoryBreakdownCalculator` folds every entry with no category into one synthetic
/// slice with an empty symbol and colour, which `SymbolBadge` and
/// `LedgerStyle.tint(forHex:)` both already handle: a visible fallback glyph in brand
/// teal rather than a blank square. That slice is deliberately never hidden — dropping
/// it would make the total understate what was actually spent.
struct CategoryShareRow: View {

    private let slice: CategorySlice
    private let currencyCode: String
    private let balancesHidden: Bool

    init(slice: CategorySlice, currencyCode: String, balancesHidden: Bool) {
        self.slice = slice
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.m) {
                SymbolBadge(
                    symbolName: slice.symbolName,
                    tint: LedgerStyle.tint(forHex: slice.colorHex),
                    size: .small
                )

                Text(slice.categoryName)
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: Spacing.s)

                Text(BudgetStyle.percentText(slice.share))
                    .font(Typography.numericCaption)
                    .foregroundStyle(Palette.textTertiary)

                ShieldedAmountLabel(
                    text: InsightsStyle.plainText(slice.amount, currencyCode: currencyCode),
                    isShielded: balancesHidden,
                    tone: .neutral,
                    emphasis: .row
                )
            }

            MeterBar(
                fraction: slice.share,
                tint: LedgerStyle.tint(forHex: slice.colorHex),
                height: Spacing.s
            )
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(BudgetStyle.percentText(slice.share)) of the period's spending")
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        CategoryShareRow(
            slice: CategorySlice(
                categoryID: UUID(),
                categoryName: "Groceries",
                symbolName: "cart.fill",
                colorHex: "#166E74",
                amount: Money(minorUnits: 18_640),
                share: 0.52
            ),
            currencyCode: "USD",
            balancesHidden: false
        )

        CategoryShareRow(
            slice: CategorySlice(
                categoryID: UUID(),
                categoryName: "Transport",
                symbolName: "bus",
                colorHex: "#C8871F",
                amount: Money(minorUnits: 9_900),
                share: 0.28
            ),
            currencyCode: "USD",
            balancesHidden: false
        )

        // The synthetic slice: no id, no glyph, no colour of its own.
        CategoryShareRow(
            slice: CategorySlice(
                categoryID: nil,
                categoryName: "Uncategorized",
                symbolName: "",
                colorHex: "",
                amount: Money(minorUnits: 7_150),
                share: 0.20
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
