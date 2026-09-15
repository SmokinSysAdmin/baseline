import Foundation
import SwiftData

/// The real `BudgetRepository`, backed by a `ModelContext`.
///
/// ## Why the sort is on `createdAt` and not on the start month
/// "Newest first" for a budget means the most recently *created* one, ordered by
/// a single `Date` column. The apparently more meaningful ordering — by the
/// month the budget starts — would need a sort across two `Int` columns
/// (`startYear`, then `startMonth`). A two-key sort is expressible, but it would
/// then disagree with `BudgetMapper`'s `MonthKey`, which is the one type allowed
/// to compare months, and the disagreement would be invisible until a budget
/// starting in January of the following year sorted before one starting in
/// December. If a screen wants month order it sorts the snapshots by their
/// `startMonth`, which is `Comparable` and tested.
///
/// See `SwiftDataTransactionRepository` for why every fetch is wrapped.
@MainActor
struct SwiftDataBudgetRepository: BudgetRepository {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [BudgetSnapshot] {
        let descriptor = FetchDescriptor<BudgetRecord>(sortBy: Self.newestFirst)
        return BudgetMapper.snapshots(from: try fetch(descriptor, operation: "all budgets"))
    }

    func active() throws -> [BudgetSnapshot] {
        let descriptor = FetchDescriptor<BudgetRecord>(
            predicate: RecordPredicates.activeBudgets(),
            sortBy: Self.newestFirst
        )
        return BudgetMapper.snapshots(from: try fetch(descriptor, operation: "active budgets"))
    }

    func byID(_ id: UUID) throws -> BudgetSnapshot? {
        var descriptor = FetchDescriptor<BudgetRecord>(predicate: RecordPredicates.budget(id: id))
        descriptor.fetchLimit = 1
        let records = try fetch(descriptor, operation: "budget by id")
        return records.first.map(BudgetMapper.snapshot(from:))
    }

    private static let newestFirst: [SortDescriptor<BudgetRecord>] = [
        SortDescriptor<BudgetRecord>(\.createdAt, order: .reverse)
    ]

    private func fetch(
        _ descriptor: FetchDescriptor<BudgetRecord>,
        operation: String
    ) throws -> [BudgetRecord] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: operation, underlying: error)
        }
    }
}
