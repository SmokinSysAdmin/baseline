import Foundation

/// Groups transactions of one `TransactionKind`, within a date range, into
/// per-category totals -- the data source for a spending/income
/// pie-or-bar-chart breakdown screen.
struct CategoryBreakdownCalculator: Sendable {
    init() {}

    /// Filters `transactions` to `kind` and to `range` (half-open: a
    /// transaction dated exactly at `range.start` is included, exactly at
    /// `range.end` is not -- see `DateRange`'s doc comment), then groups the
    /// remainder by `categoryID` into descending-by-amount slices.
    ///
    /// ## Why nil-category transactions still get a slice
    /// A transaction that has no category -- because it was never assigned
    /// one, or its category was hard-deleted -- still happened and still
    /// moved real money. Dropping it from the breakdown entirely would make
    /// `total` understate the truth, silently, with no indication to the
    /// user that anything was excluded. Folding every nil-category
    /// transaction into one synthetic `"Uncategorized"` slice keeps `total`
    /// honest while still giving the user something they can tap into to
    /// see what it was.
    ///
    /// ## Why the sort has an explicit, stable tiebreak
    /// Two categories can legitimately land on the exact same total amount
    /// (not a contrived case -- two categories both totaling $20 in a quiet
    /// week is ordinary). Sorting purely "descending by amount" leaves ties
    /// ordered however `Dictionary`'s (unordered) iteration happened to
    /// produce them, which is not guaranteed to be the same between two
    /// calls in the same process, let alone across app launches. Breaking
    /// ties by ascending category name makes the output deterministic,
    /// which matters both for tests asserting an exact slice order and for
    /// a chart that should not visibly reshuffle two equal rows on every
    /// refresh.
    func breakdown(transactions: [TransactionSnapshot], kind: TransactionKind, in range: DateRange) -> CategoryBreakdown {
        let matching = transactions.filter { $0.kind == kind && range.contains($0.date) }
        guard !matching.isEmpty else {
            return CategoryBreakdown(total: .zero, slices: [])
        }

        let total = Money.sum(matching.map { $0.amount })
        let grouped = Dictionary(grouping: matching, by: { $0.categoryID })

        let slices = grouped.map { categoryID, group -> CategorySlice in
            slice(for: categoryID, group: group, total: total)
        }.sorted(by: sliceOrdering)

        return CategoryBreakdown(total: total, slices: slices)
    }

    /// Builds a single `CategorySlice` from one category's group of
    /// transactions. `group` is guaranteed non-empty by `Dictionary(grouping:by:)`,
    /// which never produces an empty value array for a key, so reading
    /// `group[0]`'s denormalized fields below never needs a fallback.
    private func slice(for categoryID: UUID?, group: [TransactionSnapshot], total: Money) -> CategorySlice {
        let amount = Money.sum(group.map { $0.amount })
        guard let categoryID else {
            return CategorySlice(
                categoryID: nil,
                categoryName: "Uncategorized",
                symbolName: "",
                colorHex: "",
                amount: amount,
                share: amount.fraction(of: total)
            )
        }
        // All transactions in this group share the same `categoryID` by
        // construction; the denormalized name/symbol/color fields are read
        // from the first one. They could in principle differ if the source
        // category was renamed between two of these transactions being
        // recorded -- an acceptable, documented approximation, since this
        // slice can only carry one label.
        let representative = group[0]
        return CategorySlice(
            categoryID: categoryID,
            categoryName: representative.categoryName,
            symbolName: representative.categorySymbolName,
            colorHex: representative.categoryColorHex,
            amount: amount,
            share: amount.fraction(of: total)
        )
    }

    private func sliceOrdering(_ lhs: CategorySlice, _ rhs: CategorySlice) -> Bool {
        if lhs.amount != rhs.amount {
            return lhs.amount > rhs.amount
        }
        return lhs.categoryName < rhs.categoryName
    }
}
