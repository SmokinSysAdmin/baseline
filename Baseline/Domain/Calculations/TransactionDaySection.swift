import Foundation

/// One calendar day's worth of transactions, as produced by
/// `TransactionGrouper.groupedByDay`.
///
/// Named `TransactionDaySection`, not the bare `Section`, because the latter
/// collides with `SwiftUI.Section` (see `Scripts/check_layering.py`'s banned
/// type name list) -- a collision that produces a confusing shadowing error
/// rather than a clear one at every call site in the UI layer.
struct TransactionDaySection: Identifiable, Equatable, Sendable {
    /// This section's identity, for use directly as a `List`/`ForEach`
    /// `id`. A section has no identity of its own beyond which day it
    /// represents, so `day` -- already unique per section within one
    /// `groupedByDay` call -- is used rather than introducing a redundant
    /// synthetic `UUID`.
    var id: Date { day }

    /// The start of this section's calendar day (as computed by
    /// `Calendar.startOfDay(for:)`), never a timestamp with a non-zero
    /// time-of-day component.
    let day: Date

    /// Every transaction recorded on this day, sorted descending by date
    /// (newest first) with a stable `id` tiebreak for two transactions
    /// recorded at the exact same instant.
    let transactions: [TransactionSnapshot]

    /// The sum of every transaction's `signedAmount` on this day: positive
    /// when income outweighs expenses for the day, negative otherwise.
    let net: Money

    /// Deliberately just the compiler-synthesized memberwise initializer:
    /// `TransactionGrouper.groupedByDay` is the only place this type is
    /// constructed, and it already computes `day`, `transactions`, and
    /// `net` together as one unit, so there is no partial-construction case
    /// here worth guarding against with a custom initializer.
    init(day: Date, transactions: [TransactionSnapshot], net: Money) {
        self.day = day
        self.transactions = transactions
        self.net = net
    }
}
