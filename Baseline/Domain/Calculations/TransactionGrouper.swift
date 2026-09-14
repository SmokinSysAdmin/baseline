import Foundation

/// Groups a flat transaction list into one `TransactionDaySection` per
/// calendar day, for a ledger-style list view.
struct TransactionGrouper: Sendable {
    init() {}

    /// Buckets `transactions` by calendar day, per `calendar`, producing one
    /// `TransactionDaySection` per distinct day that appears.
    ///
    /// ## Why the grouping key is `startOfDay`, not the raw `date`
    /// Two transactions recorded at different times of day but on the same
    /// calendar day must land in the same section. Using
    /// `calendar.startOfDay(for:)` as the grouping key -- rather than, say,
    /// truncating to a `DateComponents` day/month/year by hand -- means the
    /// day boundary is always exactly where the *injected* calendar says
    /// midnight is, which matters across time zones and DST transitions,
    /// not merely as a display-formatting detail.
    ///
    /// ## Ordering
    /// Sections are sorted **descending** by `day` (newest first, the way a
    /// ledger reads). Within a section, transactions are sorted descending
    /// by `date`, then by `id` as a stable tiebreak: two transactions
    /// recorded at the exact same instant would otherwise have no defined
    /// relative order, and could visibly swap position between two renders
    /// of the same data.
    func groupedByDay(_ transactions: [TransactionSnapshot], calendar: Calendar) -> [TransactionDaySection] {
        let grouped = Dictionary(grouping: transactions) { calendar.startOfDay(for: $0.date) }
        let sections = grouped.map { day, dayTransactions -> TransactionDaySection in
            let sorted = dayTransactions.sorted { lhs, rhs in
                if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }
            let net = Money.sum(sorted.map { $0.signedAmount })
            return TransactionDaySection(day: day, transactions: sorted, net: net)
        }
        return sections.sorted { $0.day > $1.day }
    }
}
