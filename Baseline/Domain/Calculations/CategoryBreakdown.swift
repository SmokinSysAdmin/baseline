import Foundation

/// The result of `CategoryBreakdownCalculator.breakdown`: a total plus a
/// per-category share of it, ready to render as a pie/bar chart.
struct CategoryBreakdown: Equatable, Sendable {
    /// The sum of every slice's `amount`. Always equal to
    /// `Money.sum(slices.map(\.amount))`; kept as its own stored value
    /// rather than computed on every access because a caller commonly reads
    /// it once per render while `slices` can be iterated many times.
    let total: Money

    /// One entry per distinct category present in the filtered transactions
    /// (plus, if any transaction had no category, one synthetic
    /// "Uncategorized" entry), sorted descending by `amount`.
    let slices: [CategorySlice]
}

/// One category's contribution to a `CategoryBreakdown`.
struct CategorySlice: Equatable, Sendable {
    /// The category's id, or `nil` for the synthetic "Uncategorized" slice.
    let categoryID: UUID?

    /// Display name -- `"Uncategorized"` for the synthetic slice, otherwise
    /// the category's denormalized name as recorded on the contributing
    /// transactions.
    let categoryName: String

    /// Icon symbol name, copied from the contributing transactions'
    /// denormalized snapshot data (empty string for the synthetic
    /// "Uncategorized" slice, which has no icon of its own).
    let symbolName: String

    /// Display color, as a hex string (empty string for the synthetic
    /// "Uncategorized" slice).
    let colorHex: String

    /// This slice's magnitude within the breakdown.
    let amount: Money

    /// This slice's proportion of the enclosing `CategoryBreakdown.total`,
    /// in `0...1`. Never `NaN`/`infinity`: `Money.fraction(of:)` returns
    /// exactly `0` when the total is zero, which is why this property is a
    /// non-optional `Double` rather than `Double?`.
    let share: Double
}
