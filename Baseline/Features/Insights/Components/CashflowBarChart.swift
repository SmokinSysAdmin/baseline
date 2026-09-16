import Charts
import SwiftUI

/// The period-by-period trend: one bar per period, drawn from its net.
///
/// ## `BarMark` only — and nothing else from Swift Charts
/// This is the single place in the app that imports `Charts`, and it uses exactly one
/// mark type. No `SectorMark` (a one-value donut is `MeterRing`, hand-rolled for the
/// reasons its own doc comment gives), no `.annotation`, no `chartOverlay`/`chartProxy`.
/// Those are the parts of the API whose behaviour and layout have moved between
/// releases and whose failures show up as a misplaced or invisible overlay at runtime,
/// on a device, with nothing for a compiler to catch. A bar per period needs none of
/// them.
///
/// ## Why every period gets a bar, including the empty ones
/// `CashflowSummaryCalculator.buckets` gap-fills the span, and this view draws whatever
/// it is handed — a period with no activity renders as a bar of zero height rather than
/// being skipped. Skipping it would silently put two non-adjacent periods side by side
/// and imply a continuity that is not there. "Nothing happened that month" is a fact
/// worth seeing.
///
/// ## Why the amounts become `Double` here
/// `Money` is exact integer minor units and never becomes a `Double` for arithmetic —
/// but a bar's height is geometry, not money, and Swift Charts plots `Double`. The
/// conversion is therefore confined to this file and used for nothing but the plot;
/// every figure a user reads is still formatted from `Money` by `MoneyFormatter`.
struct CashflowBarChart: View {

    /// One bar.
    private struct CashflowPoint: Identifiable {
        let id: Int
        let label: String
        let net: Double
        let isCurrent: Bool
    }

    private let buckets: [CashflowBucket]
    private let scope: DateRangeScope

    /// - Parameters:
    ///   - buckets: The gap-filled periods, oldest first.
    ///   - scope: What one bucket covers, which decides how its label reads.
    ///
    /// No calendar parameter: every bucket's `range.start` was *already* computed in
    /// the caller's calendar, so a label is only ever a rendering of an instant the
    /// domain layer settled. Display formatting then uses the device's own locale and
    /// time zone, which is what the person reading the axis expects to see.
    init(buckets: [CashflowBucket], scope: DateRangeScope) {
        self.buckets = buckets
        self.scope = scope
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "Trend", subtitle: trendSubtitle)

            SurfaceCard {
                if points.isEmpty {
                    Text("There is nothing to plot yet.")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                } else {
                    chart
                }
            }
        }
    }

    private var chart: some View {
        Chart(points) { point in
            BarMark(
                x: .value("Period", point.label),
                y: .value("Net", point.net)
            )
            .foregroundStyle(tint(for: point))
        }
        .frame(height: 180)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Net for each of the last \(points.count) \(periodNoun)s")
        .accessibilityValue(accessibilitySummary)
    }

    // MARK: - Data

    /// The bars, oldest first, with the period on screen marked so it can be drawn at
    /// full strength while the history behind it is quieter.
    private var points: [CashflowPoint] {
        buckets.enumerated().map { index, bucket in
            CashflowPoint(
                id: index,
                label: label(for: bucket),
                net: Self.plottableValue(bucket.summary.net),
                isCurrent: index == buckets.count - 1
            )
        }
    }

    /// Teal for a period that kept money, red for one that spent more than it took in;
    /// the current period at full strength, the history behind it dimmed, so the bar
    /// the rest of the screen describes is obvious without an annotation.
    private func tint(for point: CashflowPoint) -> Color {
        let base = point.net < 0 ? Palette.negative : Palette.brand
        return point.isCurrent ? base : base.opacity(0.55)
    }

    /// `Money` in major units, for plotting only.
    ///
    /// Derived from `minorUnits` and `Money.scale` rather than from a hardcoded `100`,
    /// so a future zero-decimal or three-decimal currency does not silently plot bars a
    /// hundred times too tall.
    private static func plottableValue(_ money: Money) -> Double {
        var divisor = 1.0
        for _ in 0..<Money.scale {
            divisor *= 10
        }
        return Double(money.minorUnits) / divisor
    }

    // MARK: - Labels

    private func label(for bucket: CashflowBucket) -> String {
        switch scope {
        case .week:
            return bucket.range.start.formatted(.dateTime.day().month(.abbreviated))
        case .month:
            return bucket.range.start.formatted(.dateTime.month(.abbreviated))
        case .year:
            return bucket.range.start.formatted(.dateTime.year())
        }
    }

    private var periodNoun: String {
        switch scope {
        case .week: return "week"
        case .month: return "month"
        case .year: return "year"
        }
    }

    private var trendSubtitle: String {
        "Net per \(periodNoun), oldest first"
    }

    /// A spoken form of the bars, since the chart itself is one accessibility element.
    ///
    /// Reads the labels and whether each period was up or down rather than reciting
    /// amounts: the amounts are shielded elsewhere on this screen when privacy mode is
    /// on, and a chart description is not the place to leak them back.
    private var accessibilitySummary: String {
        points
            .map { "\($0.label): \($0.net < 0 ? "down" : "up")" }
            .joined(separator: ", ")
    }
}

#Preview {
    let calendar = Calendar.baselineUTC
    let start = calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)) ?? Date()

    CashflowBarChart(
        buckets: (0..<6).compactMap { index -> CashflowBucket? in
            guard let monthStart = calendar.date(byAdding: .month, value: index, to: start),
                  let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart)
            else {
                return nil
            }
            // A plausible run with one quiet month (index 3) and one overspent one.
            let nets = [86_000, 42_500, -18_300, 0, 51_200, 12_400]
            return CashflowBucket(
                range: DateRange(start: monthStart, end: monthEnd),
                summary: CashflowSummary(
                    income: Money(minorUnits: max(nets[index], 0)),
                    expenses: Money(minorUnits: max(-nets[index], 0)),
                    net: Money(minorUnits: nets[index]),
                    savingsRate: nets[index] == 0 ? nil : 1
                )
            )
        },
        scope: .month
    )
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
