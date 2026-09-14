import Foundation

/// Computes income/expense/net/savings-rate totals for a date range, and the
/// same summary broken into equal `DateRangeScope`-sized sub-periods for a
/// trend chart.
struct CashflowSummaryCalculator: Sendable {
    init() {}

    /// The income, expense, net, and savings-rate totals for every
    /// transaction in `transactions` that falls within `range` (half-open:
    /// see `DateRange`'s doc comment).
    ///
    /// ## Sign convention
    /// `expenses` is returned as a **positive magnitude**, never negated:
    /// the direction is already carried by the field's name, exactly the
    /// way `Money` and `TransactionSnapshot.amount` never encode direction
    /// via sign either. A caller deriving `net` manually should compute
    /// `income - expenses`, never `income + expenses`; this method already
    /// does that subtraction once so most callers never need to.
    func summary(transactions: [TransactionSnapshot], in range: DateRange) -> CashflowSummary {
        let matching = transactions.filter { range.contains($0.date) }
        let income = Money.sum(matching.filter { $0.kind == .income }.map { $0.amount })
        let expenses = Money.sum(matching.filter { $0.kind == .expense }.map { $0.amount })
        let net = income - expenses
        let savingsRate: Double? = income.isZero ? nil : Double(net.minorUnits) / Double(income.minorUnits)
        return CashflowSummary(income: income, expenses: expenses, net: net, savingsRate: savingsRate)
    }

    /// `summary(transactions:in:)`, computed independently for every
    /// `scope`-sized sub-period starting at `range.start` and continuing
    /// until `range.end` is reached.
    ///
    /// ## Gap-filling
    /// Every `scope`-sized period between `range.start` and `range.end`
    /// appears in the result, even one with zero matching transactions -- a
    /// trend chart built from this array must never be missing a bar for a
    /// quiet month, because "no activity that period" is a materially
    /// different, meaningful signal from "this data point does not exist".
    /// The zero-transaction bucket falls out naturally from calling
    /// `summary` with that period's (empty) filtered slice; there is no
    /// separate "no data" special case to get wrong.
    func buckets(
        transactions: [TransactionSnapshot],
        in range: DateRange,
        scope: DateRangeScope,
        calendar: Calendar
    ) -> [CashflowBucket] {
        let factory = DateRangeFactory()
        var results: [CashflowBucket] = []
        var cursor = range.start
        while cursor < range.end {
            let bucketRange = factory.range(for: scope, containing: cursor, calendar: calendar)
            let matching = transactions.filter { bucketRange.contains($0.date) }
            results.append(CashflowBucket(range: bucketRange, summary: summary(transactions: matching, in: bucketRange)))
            // `bucketRange.end` always advances past `cursor` for a real
            // week/month/year on a Gregorian calendar; the guard exists only
            // so a hypothetical zero-width fallback range (see
            // `DateRangeFactory.range(for:containing:calendar:)`) can never
            // turn this into an infinite loop.
            guard bucketRange.end > cursor else { break }
            cursor = bucketRange.end
        }
        return results
    }
}
