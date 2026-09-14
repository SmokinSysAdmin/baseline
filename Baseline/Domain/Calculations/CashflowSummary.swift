import Foundation

/// The result of `CashflowSummaryCalculator.summary`: income, expenses, and
/// the net and savings rate derived from them, for one date range.
struct CashflowSummary: Equatable, Sendable {
    /// Total income in the range, as a non-negative magnitude.
    let income: Money

    /// Total expenses in the range, as a non-negative magnitude -- **not**
    /// negated for display. See `CashflowSummaryCalculator`'s doc comment
    /// for the full sign-convention rationale; the short version is that
    /// direction is already carried by this property's name, the same way
    /// `Money` itself never encodes direction via sign.
    let expenses: Money

    /// `income - expenses`. May be negative, when spending exceeded income
    /// for the range.
    let net: Money

    /// `net` divided by `income`, e.g. `0.25` for a 25% savings rate.
    ///
    /// `nil` specifically when `income` is zero: a ratio against zero income
    /// has no meaningful value, and returning `0` in that case would be
    /// indistinguishable from "this period broke exactly even" or "spent
    /// exactly everything earned" -- both of which are materially different
    /// financial statements from "there was no income to compute a rate
    /// against in the first place". Callers must branch on `nil`, not
    /// compare against `0`.
    let savingsRate: Double?
}

/// One period's `CashflowSummary`, as produced by
/// `CashflowSummaryCalculator.buckets`, tagged with the period it covers.
struct CashflowBucket: Equatable, Sendable {
    /// The half-open range this bucket summarizes.
    let range: DateRange

    /// The summary of every transaction that falls within `range`.
    let summary: CashflowSummary
}
