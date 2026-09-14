import Foundation

/// A single computed due-date produced by `RecurrenceScheduler`, paired with
/// the occurrence index that produced it and the rule it belongs to.
///
/// This is a pure computation result, not a persisted record: nothing about
/// posting a transaction from an occurrence is modeled here. Its only job is
/// to carry enough information -- via `occurrenceKey` -- for a later posting
/// step to be idempotent: re-running the scheduler over the same rule before
/// its `occurrenceIndex` cursor advances must always be able to recognize
/// "this exact occurrence was already posted" rather than posting a
/// duplicate transaction.
///
/// ## Why this is a separate type rather than a bare `Date`
/// `RecurrenceScheduler.dueOccurrences` could return `[Date]`, but a caller
/// posting transactions from that list would then have to re-derive which
/// index each date corresponds to (fragile: it would have to assume the
/// list is contiguous and re-count from `rule.occurrenceIndex`) purely to
/// build an idempotency key. Carrying `index` and `ruleID` alongside `date`
/// removes that re-derivation entirely -- `occurrenceKey` is always
/// available directly on the value the caller already has in hand.
struct RecurrenceOccurrence: Equatable, Hashable, Sendable {
    /// The `RecurringRuleSnapshot.id` this occurrence was computed for.
    let ruleID: UUID

    /// This occurrence's position relative to the rule's anchor date (see
    /// `RecurrenceScheduler.date(forOccurrenceIndex:anchor:cadence:calendar:)`).
    let index: Int

    /// The calendar date this occurrence falls due.
    let date: Date

    /// A stable, idempotency-key-shaped string identifying this exact
    /// occurrence: `"<rule uuid>#<index>"`. Two calls that recompute the
    /// same `(ruleID, index)` pair -- which they always will, since
    /// occurrences are derived purely from the rule's anchor, never mutable
    /// state -- produce an identical key, which is exactly what a posting
    /// step needs to detect "already posted this one" before writing a new
    /// transaction.
    var occurrenceKey: String {
        "\(ruleID.uuidString)#\(index)"
    }
}
