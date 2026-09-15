import Foundation
import SwiftData

/// The real `TransactionRepository`, backed by a `ModelContext`.
///
/// ## Sorting happens in the store, on a primitive column
/// Every descriptor here sorts on `\.date`, a plain non-optional `Date`. That is
/// a hard constraint, not a preference: a `SortDescriptor` on the computed `kind`
/// bridge cannot work, because the store has no such column — it only knows
/// `kindRaw`. The same reasoning that keeps `#Predicate` off enum bridges keeps
/// `SortDescriptor` off them too, so sorts are restricted to the raw and
/// primitive properties: `date`, `createdAt`, `sortIndex`, `name`.
///
/// ## Why every fetch is wrapped
/// `context.fetch` throws, and the error it throws is a store-level one whose
/// text can contain a file path. Wrapping it in `ServiceError.fetchFailed`
/// immediately means the path never reaches a view and the call site has one
/// error type to handle.
@MainActor
struct SwiftDataTransactionRepository: TransactionRepository {

    private let context: ModelContext

    /// - Parameter context: In the app this is the container's `mainContext`;
    ///   in a test it is a context on an in-memory container from
    ///   `ModelContainerFactory.makeInMemoryContainer()`.
    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [TransactionSnapshot] {
        let descriptor = FetchDescriptor<TransactionRecord>(sortBy: Self.newestFirst)
        return TransactionMapper.snapshots(from: try fetch(descriptor, operation: "all transactions"))
    }

    func inRange(_ range: DateRange) throws -> [TransactionSnapshot] {
        let descriptor = FetchDescriptor<TransactionRecord>(
            predicate: RecordPredicates.transactions(inRangeFrom: range.start, to: range.end),
            sortBy: Self.newestFirst
        )
        return TransactionMapper.snapshots(from: try fetch(descriptor, operation: "transactions in range"))
    }

    func byID(_ id: UUID) throws -> TransactionSnapshot? {
        var descriptor = FetchDescriptor<TransactionRecord>(
            predicate: RecordPredicates.transaction(id: id)
        )
        // A UUID identifies at most one row, so stop the store after the first
        // match rather than materializing a whole result set to read `.first`.
        descriptor.fetchLimit = 1
        let records = try fetch(descriptor, operation: "transaction by id")
        return records.first.map(TransactionMapper.snapshot(from:))
    }

    /// Newest first: the ordering every transaction list in the app uses, so it
    /// is spelled once.
    ///
    /// The explicit `SortDescriptor<TransactionRecord>` generic is not
    /// redundant noise — being explicit keeps the key path unambiguous and makes
    /// it obvious at a glance which record type is being sorted.
    private static let newestFirst: [SortDescriptor<TransactionRecord>] = [
        SortDescriptor<TransactionRecord>(\.date, order: .reverse)
    ]

    /// Runs a descriptor, translating store failures into `ServiceError`.
    private func fetch(
        _ descriptor: FetchDescriptor<TransactionRecord>,
        operation: String
    ) throws -> [TransactionRecord] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: operation, underlying: error)
        }
    }
}
