import Foundation
import SwiftData

/// The real `RecurringRuleRepository`, backed by a `ModelContext`.
///
/// ## Sorting on a cache is fine; deciding on one is not
/// All three methods sort on `nextDueDate`, the record's denormalized cache.
/// That is acceptable here in a way it would not be in the posting service: a
/// stale cache changes the *order* of a list, which is cosmetic and self-heals
/// the next time the rule is saved or an occurrence is posted. The posting
/// decision, by contrast, is recomputed from `anchorDate` + `cadence` +
/// `occurrenceIndex` by `RecurrenceScheduler` every time, so a stale cache can
/// never cause a wrong or missed post. See `RecurringRuleRepository`'s own note.
///
/// See `SwiftDataTransactionRepository` for why every fetch is wrapped.
@MainActor
struct SwiftDataRecurringRuleRepository: RecurringRuleRepository {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [RecurringRuleSnapshot] {
        let descriptor = FetchDescriptor<RecurringRuleRecord>(sortBy: Self.soonestFirst)
        return RecurringRuleMapper.snapshots(from: try fetch(descriptor, operation: "all recurring rules"))
    }

    func active() throws -> [RecurringRuleSnapshot] {
        let descriptor = FetchDescriptor<RecurringRuleRecord>(
            predicate: RecordPredicates.activeRecurringRules(),
            sortBy: Self.soonestFirst
        )
        return RecurringRuleMapper.snapshots(from: try fetch(descriptor, operation: "active recurring rules"))
    }

    func dueBefore(_ cutoff: Date) throws -> [RecurringRuleSnapshot] {
        let descriptor = FetchDescriptor<RecurringRuleRecord>(
            predicate: RecordPredicates.recurringRulesDue(before: cutoff),
            sortBy: Self.soonestFirst
        )
        return RecurringRuleMapper.snapshots(from: try fetch(descriptor, operation: "recurring rules due"))
    }

    /// Soonest due first, with `name` as the tie-break so that several rules
    /// falling on the same day (the 1st of the month is crowded) keep a stable
    /// order between fetches instead of reshuffling.
    private static let soonestFirst: [SortDescriptor<RecurringRuleRecord>] = [
        SortDescriptor<RecurringRuleRecord>(\.nextDueDate, order: .forward),
        SortDescriptor<RecurringRuleRecord>(\.name, order: .forward)
    ]

    private func fetch(
        _ descriptor: FetchDescriptor<RecurringRuleRecord>,
        operation: String
    ) throws -> [RecurringRuleRecord] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: operation, underlying: error)
        }
    }
}
