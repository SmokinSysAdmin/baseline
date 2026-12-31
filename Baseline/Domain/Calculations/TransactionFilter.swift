import Foundation

/// Applies a `TransactionFilterCriteria` to a list of transactions.
///
/// Every axis present in the criteria is AND-ed together: a transaction must
/// satisfy all of them, not just one, to be kept. `TransactionFilterCriteria`'s
/// "empty" value per axis (see its doc comment) means that axis is skipped
/// entirely rather than evaluated and always passing, so an unconstrained
/// axis costs nothing per transaction.
struct TransactionFilter: Sendable {
    init() {}

    /// The subset of `transactions` that satisfies every constrained axis of
    /// `criteria`, preserving the input's relative order.
    ///
    /// This type only filters; it never re-sorts or re-groups its input --
    /// see `TransactionGrouper` for day-based ordering, which is a distinct
    /// concern applied, if needed, after filtering.
    func apply(_ criteria: TransactionFilterCriteria, to transactions: [TransactionSnapshot]) -> [TransactionSnapshot] {
        guard !criteria.isEmpty else { return transactions }
        return transactions.filter { matches($0, criteria) }
    }

    private func matches(_ transaction: TransactionSnapshot, _ criteria: TransactionFilterCriteria) -> Bool {
        if !criteria.accountIDs.isEmpty {
            guard let accountID = transaction.accountID, criteria.accountIDs.contains(accountID) else {
                return false
            }
        }
        if !criteria.categoryIDs.isEmpty {
            guard let categoryID = transaction.categoryID, criteria.categoryIDs.contains(categoryID) else {
                return false
            }
        }
        if !criteria.kinds.isEmpty, !criteria.kinds.contains(transaction.kind) {
            return false
        }
        if let reconciled = criteria.reconciled, transaction.isReconciled != reconciled {
            return false
        }
        // Both amount bounds are inclusive by design: a user filtering "at
        // least $20" almost always means a transaction of exactly $20.00
        // should show up, not be excluded by a hair's-width `>` comparison.
        if let minAmount = criteria.minAmount, transaction.amount < minAmount {
            return false
        }
        if let maxAmount = criteria.maxAmount, transaction.amount > maxAmount {
            return false
        }
        if let dateRange = criteria.dateRange, !dateRange.contains(transaction.date) {
            return false
        }
        if !criteria.searchText.isEmpty, !matchesSearchText(transaction, criteria.searchText) {
            return false
        }
        return true
    }

    /// Case- and diacritic-insensitive substring match against `note` or
    /// `payee`.
    ///
    /// ## Why `range(of:options:)` and not `lowercased().contains(_:)`
    /// `lowercased().contains(_:)` is only case-insensitive: it still treats
    /// `"café"` and `"cafe"` as different strings, because lowercasing does
    /// not strip diacritical marks. A user typing an unaccented "cafe" into
    /// search must still find a payee stored as `"Café"` -- `String.range(of:
    /// options:)` with `[.caseInsensitive, .diacriticInsensitive]` performs
    /// exactly that comparison using Foundation's own locale-aware string
    /// search, rather than this type hand-rolling Unicode normalization
    /// (which is exactly the kind of subtly-wrong-for-non-ASCII-input code
    /// this codebase avoids writing itself).
    private func matchesSearchText(_ transaction: TransactionSnapshot, _ query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if transaction.note.range(of: query, options: options) != nil {
            return true
        }
        if transaction.payee.range(of: query, options: options) != nil {
            return true
        }
        return false
    }
}
