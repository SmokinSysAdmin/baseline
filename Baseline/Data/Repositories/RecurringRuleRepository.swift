import Foundation

/// Read access to recurring rules, expressed only in domain value types.
///
/// See `TransactionRepository` for why this layer exists, why it returns
/// snapshots, and why it is `@MainActor`.
///
/// ## `dueBefore(_:)` is a display convenience, not the posting query
/// `dueBefore(_:)` narrows on the record's denormalized `nextDueDate` cache, so
/// it is exactly right for "what is coming up" on a screen and exactly wrong as
/// the input to a posting pass. Two reasons:
///
/// 1. **It is a cache.** `nextDueDate` is recomputed whenever a rule is edited
///    or an occurrence is posted, but nothing forces it to be correct — the
///    `@Model` doc says as much. A stale value here costs a row in a list; a
///    stale value driving posting would skip a bill.
/// 2. **The boundary is strict.** The underlying predicate is
///    `nextDueDate < cutoff`, so a rule due at exactly the cutoff instant is
///    excluded. `RecurrenceScheduler.dueOccurrences` treats its `asOf` boundary
///    as *inclusive*, because a bill due today must be postable today.
///
/// `RecurringPostingService` therefore fetches with `active()` and lets the
/// scheduler decide, and deliberately does not use this method. The rule count
/// is in the tens, so the wider fetch costs nothing measurable.
@MainActor
protocol RecurringRuleRepository {

    /// Every rule, paused ones included, soonest due first.
    ///
    /// The management screen needs paused rules in order to let the user resume
    /// one.
    func all() throws -> [RecurringRuleSnapshot]

    /// Rules the user has not paused, soonest due first.
    func active() throws -> [RecurringRuleSnapshot]

    /// Active rules whose cached next due date falls strictly before `cutoff`,
    /// soonest first — the "upcoming" / "overdue" list on the recurring screen.
    ///
    /// See the type's note above: this reads a cache and uses a strict `<`, so
    /// it must not be used to decide what to post.
    func dueBefore(_ cutoff: Date) throws -> [RecurringRuleSnapshot]
}
