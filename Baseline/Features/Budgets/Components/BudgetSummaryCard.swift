import SwiftUI

/// One whole budget, summarised: its name, how far through its overall limit the
/// month is, and what is left across every category it tracks.
///
/// This is the budgets list's row. It is a card rather than a list row because a
/// budget carries four figures and a meter — packed into a single-line row they
/// would each be too small to read, and the meter is the whole point of the screen.
///
/// ## Why the fraction is derived here and not passed in
/// `report.totalSpent.fraction(of:)` is exact integer arithmetic with a documented
/// zero-total guard (`Money.fraction(of:)` returns `0`, never `NaN`), so there is
/// nothing a view model could add by computing it a layer earlier — and pulling it
/// out would mean two values that have to be kept consistent instead of one.
struct BudgetSummaryCard: View {

    private let report: BudgetReport
    private let currencyCode: String
    private let balancesHidden: Bool

    init(report: BudgetReport, currencyCode: String, balancesHidden: Bool) {
        self.report = report
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header
                MeterBar(fraction: fraction, tint: BudgetStyle.tint(for: report.overallState))
                footer
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Pieces

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(report.budgetName)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Text(BudgetStyle.stateLabel(for: report.overallState))
                    .font(Typography.caption)
                    .foregroundStyle(BudgetStyle.tint(for: report.overallState))
            }

            Spacer(minLength: Spacing.s)

            Text(BudgetStyle.percentText(fraction))
                .font(Typography.numeric)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(spendSummary)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)

                Text(lineSummary)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: Spacing.s)

            if let remaining = report.totalRemaining {
                VStack(alignment: .trailing, spacing: Spacing.hair) {
                    ShieldedAmountLabel(
                        text: BudgetStyle.amountText(remaining, currencyCode: currencyCode),
                        isShielded: balancesHidden,
                        tone: BudgetStyle.remainingTone(for: remaining),
                        emphasis: .row
                    )

                    Text(BudgetStyle.remainingCaption(for: remaining))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
            }
        }
    }

    // MARK: - Derived values

    /// Spend against the overall limit, or `0` when this budget has no limits at
    /// all to measure against.
    private var fraction: Double {
        guard let limit = report.totalLimit else { return 0 }
        return report.totalSpent.fraction(of: limit)
    }

    private var spendSummary: String {
        let spent = BudgetStyle.amountText(report.totalSpent, currencyCode: currencyCode)
        guard let limit = report.totalLimit else {
            return "\(spent) spent · no limit set yet"
        }
        return "\(spent) of \(BudgetStyle.amountText(limit, currencyCode: currencyCode))"
    }

    /// How many categories this budget watches. Stated because a budget with one
    /// category and a budget with nine both render as a single meter, and the
    /// difference matters when the user is deciding which one to open.
    private var lineSummary: String {
        report.lines.count == 1 ? "1 category" : "\(report.lines.count) categories"
    }
}

#Preview {
    let groceries = BudgetLine(
        categoryID: UUID(),
        categoryName: "Groceries",
        symbolName: "cart.fill",
        colorHex: "#166E74",
        limit: Money(minorUnits: 25_000),
        spent: Money(minorUnits: 21_500),
        remaining: Money(minorUnits: 3_500),
        fraction: 0.86,
        state: .nearLimit
    )
    let transport = BudgetLine(
        categoryID: UUID(),
        categoryName: "Transport",
        symbolName: "bus",
        colorHex: "#C8871F",
        limit: Money(minorUnits: 10_000),
        spent: Money(minorUnits: 4_200),
        remaining: Money(minorUnits: 5_800),
        fraction: 0.42,
        state: .under
    )

    VStack(spacing: Spacing.l) {
        BudgetSummaryCard(
            report: BudgetReport(
                budgetID: UUID(),
                budgetName: "Monthly essentials",
                month: MonthKey(year: 2025, month: 3),
                totalLimit: Money(minorUnits: 35_000),
                totalSpent: Money(minorUnits: 25_700),
                totalRemaining: Money(minorUnits: 9_300),
                lines: [groceries, transport]
            ),
            currencyCode: "USD",
            balancesHidden: false
        )

        BudgetSummaryCard(
            report: BudgetReport(
                budgetID: UUID(),
                budgetName: "Eating out",
                month: MonthKey(year: 2025, month: 3),
                totalLimit: Money(minorUnits: 8_000),
                totalSpent: Money(minorUnits: 9_450),
                totalRemaining: Money(minorUnits: -1_450),
                lines: [groceries]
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
