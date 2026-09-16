import SwiftUI

/// Where the period's spending went: one row per category, largest first.
///
/// ## Why a list of meters and not a pie
/// Comparing angles is harder than comparing lengths, and a pie with a dozen slices is
/// mostly a legend. Rows also give every category room for its name and its amount,
/// which is what someone reading this screen is actually after. This is the same
/// reasoning `MeterRing`'s doc comment gives for staying hand-rolled: a chart library
/// is not needed to draw a proportion.
///
/// ## Why the rows are keyed by position
/// `CategorySlice` is not `Identifiable` — its `categoryID` is `nil` for the synthetic
/// uncategorised slice, so there is no non-optional identity to use. The list is
/// rebuilt whole whenever the window changes and is never reordered in place, so the
/// slice's position is a stable enough key; the alternative, keying by name, would
/// collide the day two categories share one.
struct CategoryBreakdownSection: View {

    private let breakdown: CategoryBreakdown
    private let currencyCode: String
    private let balancesHidden: Bool

    init(breakdown: CategoryBreakdown, currencyCode: String, balancesHidden: Bool) {
        self.breakdown = breakdown
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "Where it went", subtitle: subtitle)

            SurfaceCard {
                if breakdown.slices.isEmpty {
                    Text("Nothing was spent in this period, so there is nothing to break down.")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        ForEach(Array(breakdown.slices.enumerated()), id: \.offset) { pair in
                            CategoryShareRow(
                                slice: pair.element,
                                currencyCode: currencyCode,
                                balancesHidden: balancesHidden
                            )
                        }
                    }
                }
            }
        }
    }

    /// The total, stated once above the rows so no row has to imply it.
    ///
    /// Hidden while balances are shielded: the individual amounts are masked by
    /// `ShieldedAmountLabel`, and printing the total in plain text would hand back the
    /// order of magnitude the mask exists to withhold.
    private var subtitle: String {
        guard !balancesHidden else { return "\(breakdown.slices.count) categories" }
        let total = InsightsStyle.plainText(breakdown.total, currencyCode: currencyCode)
        return breakdown.slices.count == 1
            ? "\(total) across one category"
            : "\(total) across \(breakdown.slices.count) categories"
    }
}

#Preview {
    CategoryBreakdownSection(
        breakdown: CategoryBreakdown(
            total: Money(minorUnits: 35_690),
            slices: [
                CategorySlice(
                    categoryID: UUID(),
                    categoryName: "Groceries",
                    symbolName: "cart.fill",
                    colorHex: "#166E74",
                    amount: Money(minorUnits: 18_640),
                    share: 0.5223
                ),
                CategorySlice(
                    categoryID: UUID(),
                    categoryName: "Transport",
                    symbolName: "bus",
                    colorHex: "#C8871F",
                    amount: Money(minorUnits: 12_050),
                    share: 0.3376
                ),
                CategorySlice(
                    categoryID: nil,
                    categoryName: "Uncategorized",
                    symbolName: "",
                    colorHex: "",
                    amount: Money(minorUnits: 5_000),
                    share: 0.1401
                )
            ]
        ),
        currencyCode: "USD",
        balancesHidden: false
    )
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
