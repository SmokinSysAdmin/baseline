import Foundation
import SwiftData

/// Turns due recurrences into real transactions.
///
/// ## Where this runs, and what that demands of it
/// The catch-up pass is called from a root view's `.task` on foreground
/// transition — not from `App.init`, not from a view `init`. Two consequences
/// shape the whole type:
///
/// * **It must be cheap.** It runs while the user is waiting to see their
///   balance. So it does one fetch of the active rules, one small fetch per
///   candidate occurrence, and exactly one `save` for the whole pass.
/// * **It must be idempotent.** SwiftUI may run the same `.task` again after a
///   scene change, a second window on iPad, or a Preview re-render, and the user
///   may background and foreground the app twice in a second. Running the pass
///   twice must post nothing the second time.
///
/// ## Idempotency is an explicit check, not a constraint
/// Before every insert, this fetches with
/// `RecordPredicates.transaction(occurrenceKey:)` and skips if anything comes
/// back. `@Attribute(.unique)` on `occurrenceKey` would give the same guarantee
/// for free and is deliberately not used: every hand-entered transaction shares
/// the `""` default, so a unique constraint would make each new manual entry
/// *upsert over* the previous one — silently destroying data. Unique attributes
/// are also incompatible with CloudKit sync, which this schema is keeping the
/// door open for. An explicit fetch costs one indexed lookup per candidate and
/// cannot do that damage.
///
/// ## Auto-post defaults off
/// `RecurringRuleRecord.autoPost` is `false` by default, and the automatic pass
/// only considers rules where it is `true`. A budgeting app that invents
/// transactions the user did not enter destroys their trust in every total it
/// shows, so posting is opt-in per rule. `postSingle(ruleID:asOf:calendar:)`
/// ignores the flag — it *is* the user asking, one tap at a time.
@MainActor
struct RecurringPostingService {

    /// How many occurrences a single pass may post, across all rules.
    ///
    /// A rule anchored years ago that was never posted owes hundreds of
    /// occurrences. Backfilling all of them on a foreground transition would
    /// stall the launch and bury the user's recent spending under history they
    /// did not ask for, so the pass posts the *earliest* outstanding ones up to
    /// this cap and leaves the rest for subsequent passes.
    nonisolated static let defaultBackfillLimit = 24

    private let context: ModelContext
    private let scheduler: RecurrenceScheduler

    init(context: ModelContext, scheduler: RecurrenceScheduler = RecurrenceScheduler()) {
        self.context = context
        self.scheduler = scheduler
    }

    /// Posts every outstanding occurrence of every auto-posting rule that is due
    /// at or before `asOf`, up to `limit` occurrences in total, and returns how
    /// many transactions were actually inserted.
    ///
    /// The return value counts *inserts*, so a second call with the same `asOf`
    /// returns `0` — which is the observable form of the idempotency guarantee
    /// and the easiest thing for a test to assert.
    @discardableResult
    func postDueOccurrences(
        asOf: Date,
        calendar: Calendar,
        limit: Int = RecurringPostingService.defaultBackfillLimit
    ) throws -> Int {
        guard limit > 0 else { return 0 }

        let rules = try activeRules().filter { $0.autoPost }
        guard !rules.isEmpty else { return 0 }

        var posted = 0
        for rule in rules {
            let remaining = limit - posted
            guard remaining > 0 else { break }
            let postedForRule = try post(rule: rule, asOf: asOf, calendar: calendar, limit: remaining)
            posted += postedForRule
        }

        // One commit for the whole pass, and an unconditional one. Saving per
        // rule would multiply the cost of the cheapest thing this method does.
        // Saving only when `posted > 0` would be the subtle bug: a pass that
        // found every occurrence already posted still advances each rule's
        // `occurrenceIndex` past them, so skipping the commit would leave those
        // advances sitting dirty in the context and make the next pass redo the
        // same duplicate lookups forever.
        try context.saveOrThrow(operation: "post due recurrences")
        return posted
    }

    /// Posts the single next outstanding occurrence of one rule — the one-tap
    /// manual "Post" action on the recurring screen.
    ///
    /// Returns `1` when a transaction was inserted and `0` when nothing was due
    /// or the occurrence had already been posted, so the UI can say "Posted" or
    /// "Already up to date" without a second query.
    ///
    /// Ignores `autoPost`: the user tapping Post *is* the authorization. It does
    /// respect `isActive` and `endDate`, because those are the rule's own
    /// definition of when it applies, and `RecurrenceScheduler` enforces both.
    @discardableResult
    func postSingle(ruleID: UUID, asOf: Date, calendar: Calendar) throws -> Int {
        let record = try rule(ruleID)
        let posted = try post(rule: record, asOf: asOf, calendar: calendar, limit: 1)
        // Unconditional for the same reason as the catch-up pass: even a tap
        // that posted nothing may have advanced the rule past an occurrence that
        // was already in the store.
        try context.saveOrThrow(operation: "post single recurrence")
        return posted
    }

    // MARK: - Private

    /// Posts up to `limit` outstanding occurrences of one rule without saving.
    ///
    /// Advances `occurrenceIndex` past every occurrence it *considered*, whether
    /// it inserted one or skipped a duplicate: a skipped occurrence is one that
    /// is already in the store, so leaving the index behind would make every
    /// future pass re-examine it forever.
    private func post(
        rule record: RecurringRuleRecord,
        asOf: Date,
        calendar: Calendar,
        limit: Int
    ) throws -> Int {
        let snapshot = RecurringRuleMapper.snapshot(from: record)
        let occurrences = scheduler.dueOccurrences(
            rule: snapshot,
            asOf: asOf,
            calendar: calendar,
            limit: limit
        )
        guard !occurrences.isEmpty else { return 0 }

        var posted = 0
        for occurrence in occurrences {
            let key = occurrence.occurrenceKey
            // A blank key would match every manual transaction (they all keep
            // the `""` default), so it can never be used as an idempotency key.
            // `RecurrenceOccurrence` always builds a non-empty one; this guard
            // exists so that invariant is checked rather than assumed.
            guard !key.isEmpty else { continue }
            let alreadyPosted = try occurrenceIsPosted(key: key)
            if alreadyPosted { continue }
            insertTransaction(for: occurrence, from: record, key: key, stampedAt: asOf)
            posted += 1
        }

        if let last = occurrences.last {
            record.occurrenceIndex = max(record.occurrenceIndex, last.index + 1)
        }
        refreshNextDueDate(of: record, calendar: calendar)
        return posted
    }

    /// Builds and inserts the transaction for one occurrence.
    ///
    /// Insert first, then assign `account` and `category` — the `@Model` types
    /// require it, see `TransactionService`'s note. The rule's own relationships
    /// are handed straight across, including when they are `nil`: a rule can
    /// outlive the account it drew from, and the occurrence is still real money
    /// that must be recorded. `TransactionMapper` displays such a row as
    /// "Unassigned" rather than dropping it.
    private func insertTransaction(
        for occurrence: RecurrenceOccurrence,
        from rule: RecurringRuleRecord,
        key: String,
        stampedAt now: Date
    ) {
        let record = TransactionRecord()
        context.insert(record)

        // Magnitude only: direction lives in `kind`, never in the sign.
        record.amountMinorUnits = Money(minorUnits: rule.amountMinorUnits).magnitude.minorUnits
        record.kindRaw = rule.kindRaw
        record.date = occurrence.date
        record.note = rule.note
        // The rule's name is the best payee the app has — it is what the user
        // typed to describe the bill ("Rent", "Gym") and what they will scan for
        // in the list.
        record.payee = rule.name
        record.originRuleID = rule.id
        record.occurrenceKey = key
        record.createdAt = now
        record.updatedAt = now

        record.account = rule.account
        record.category = rule.category
        if let account = rule.account {
            record.currencyCode = account.currencyCode
        }
    }

    /// Whether a transaction for this occurrence key already exists.
    private func occurrenceIsPosted(key: String) throws -> Bool {
        var descriptor = FetchDescriptor<TransactionRecord>(
            predicate: RecordPredicates.transaction(occurrenceKey: key)
        )
        descriptor.fetchLimit = 1
        let existing: [TransactionRecord]
        do {
            existing = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "posted occurrence lookup", underlying: error)
        }
        return !existing.isEmpty
    }

    /// Recomputes the rule's denormalized `nextDueDate` from its freshly
    /// advanced state.
    ///
    /// When the scheduler returns `nil` — the rule is paused, or the next
    /// occurrence would fall past `endDate` — the cached value is left exactly as
    /// it was rather than being cleared or pushed into the future.
    /// `nextDueDate` is non-optional in storage and is only ever used to *narrow*
    /// a fetch, so a stale value can cost an unnecessary fetch and can never post
    /// a wrong transaction; inventing a sentinel date would be a value the rest
    /// of the app has to learn to distrust.
    private func refreshNextDueDate(of record: RecurringRuleRecord, calendar: Calendar) {
        let refreshed = RecurringRuleMapper.snapshot(from: record)
        if let next = scheduler.nextDueDate(rule: refreshed, calendar: calendar) {
            record.nextDueDate = next
        }
    }

    /// Every rule the user has not paused.
    ///
    /// Uses `RecordPredicates.activeRecurringRules()` rather than
    /// `recurringRulesDue(before:)`, even though the latter looks like the
    /// narrower and therefore better query. It is the wrong one here for two
    /// reasons: it reads the `nextDueDate` cache, which nothing guarantees is
    /// current, and its boundary is a strict `<`, so a rule due at exactly `asOf`
    /// would be excluded — while `RecurrenceScheduler` treats `asOf` as
    /// inclusive, because a bill due today must be postable today. A rule count
    /// in the tens makes the wider fetch free, so correctness wins outright.
    private func activeRules() throws -> [RecurringRuleRecord] {
        let descriptor = FetchDescriptor<RecurringRuleRecord>(
            predicate: RecordPredicates.activeRecurringRules(),
            sortBy: [SortDescriptor<RecurringRuleRecord>(\.nextDueDate, order: .forward)]
        )
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "active recurring rules", underlying: error)
        }
    }

    private func rule(_ id: UUID) throws -> RecurringRuleRecord {
        var descriptor = FetchDescriptor<RecurringRuleRecord>(
            predicate: RecordPredicates.recurringRule(id: id)
        )
        descriptor.fetchLimit = 1
        let records: [RecurringRuleRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "recurring rule by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: "Recurring rule", id: id)
        }
        return record
    }
}
