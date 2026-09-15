import Foundation
import SwiftData

/// Converts between `RecurringRuleRecord` and `RecurringRuleSnapshot`.
///
/// ## What is *not* on the snapshot: `nextDueDate`
/// The record carries a denormalized `nextDueDate`; the snapshot does not, and
/// that asymmetry is deliberate. `nextDueDate` is a **cache** whose only job is
/// to let `RecordPredicates.recurringRulesDue(before:)` narrow a fetch. The
/// authoritative answer to "when is this rule next due" is
/// `RecurrenceScheduler.nextDueDate(rule:calendar:)`, recomputed from
/// `anchorDate`, `cadence` and `occurrenceIndex` — which is why the snapshot
/// carries those three and nothing derived from them. Putting the cached value
/// on the snapshot would invite a view to read a stale date instead of asking
/// the scheduler, and a stale date shown as "Due tomorrow" is a visible bug
/// where a stale date used only to narrow a fetch is at worst a wasted fetch.
///
/// ## nil relationships, again
/// `account` and `category` are `.nullify` from the other side, so a rule can
/// legitimately outlive the account it was drawing from. The snapshot keeps the
/// IDs optional and `RecurringPostingService` posts the occurrence anyway, with
/// a `nil` account — the money is real even if its account was deleted, and
/// `TransactionMapper` already knows how to display that.
struct RecurringRuleMapper {

    /// Reads a record into an immutable snapshot.
    ///
    /// `RecurringRuleSnapshot.init` normalizes the amount to its magnitude, so
    /// a record that somehow holds a negative amount still produces a sane
    /// snapshot; direction lives in `kind`, never in the sign.
    static func snapshot(from record: RecurringRuleRecord) -> RecurringRuleSnapshot {
        RecurringRuleSnapshot(
            id: record.id,
            name: record.name,
            amount: Money(minorUnits: record.amountMinorUnits),
            kind: record.kind,
            cadence: record.cadence,
            anchorDate: record.anchorDate,
            occurrenceIndex: record.occurrenceIndex,
            endDate: record.endDate,
            isActive: record.isActive,
            autoPost: record.autoPost,
            note: record.note,
            accountID: record.account?.id,
            categoryID: record.category?.id
        )
    }

    /// Maps a whole fetch result, preserving the fetch's order.
    static func snapshots(from records: [RecurringRuleRecord]) -> [RecurringRuleSnapshot] {
        records.map(snapshot(from:))
    }

    /// Copies the scalar, user-editable fields of `draft` onto `record`.
    ///
    /// ## What this deliberately does not touch
    /// * **Relationships.** Resolved from the draft's IDs by the service, after
    ///   the record is inserted.
    /// * **`occurrenceIndex`.** This is posting *progress*, not configuration.
    ///   An edit form that reset it to zero would make the next posting pass
    ///   re-post every occurrence since the anchor; the idempotency check in
    ///   `RecurringPostingService` would catch the duplicates, but the rule's
    ///   own progress would be wrong. Only the posting service advances it.
    /// * **`nextDueDate`.** Recomputed by the service after applying the draft,
    ///   because the draft can move `anchorDate` or `cadence` and invalidate the
    ///   cache.
    /// * **`isActive`.** Pausing a rule is its own operation.
    /// * **`createdAt`.**
    ///
    /// ## Assumed `RecurringRuleDraft` shape
    /// Owned by `Baseline/Domain/Validation`. This is the only place in the data
    /// layer that reads its scalar fields.
    static func apply(_ draft: RecurringRuleDraft, to record: RecurringRuleRecord) {
        record.name = draft.name
        record.amountMinorUnits = draft.amount.magnitude.minorUnits
        record.kind = draft.kind
        record.cadence = draft.cadence
        record.anchorDate = draft.anchorDate
        record.endDate = draft.endDate
        record.autoPost = draft.autoPost
        record.note = draft.note
    }
}
