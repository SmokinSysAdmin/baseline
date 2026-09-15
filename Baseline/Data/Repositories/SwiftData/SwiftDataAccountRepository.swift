import Foundation
import SwiftData

/// The real `AccountRepository`, backed by a `ModelContext`.
///
/// See `SwiftDataTransactionRepository` for why sorts stay on primitive columns
/// and why every fetch is wrapped.
@MainActor
struct SwiftDataAccountRepository: AccountRepository {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [AccountSnapshot] {
        let descriptor = FetchDescriptor<AccountRecord>(sortBy: Self.userOrder)
        return AccountMapper.snapshots(from: try fetch(descriptor, operation: "all accounts"))
    }

    func unarchived() throws -> [AccountSnapshot] {
        let descriptor = FetchDescriptor<AccountRecord>(
            predicate: RecordPredicates.unarchivedAccounts(),
            sortBy: Self.userOrder
        )
        return AccountMapper.snapshots(from: try fetch(descriptor, operation: "unarchived accounts"))
    }

    func byID(_ id: UUID) throws -> AccountSnapshot? {
        var descriptor = FetchDescriptor<AccountRecord>(predicate: RecordPredicates.account(id: id))
        descriptor.fetchLimit = 1
        let records = try fetch(descriptor, operation: "account by id")
        return records.first.map(AccountMapper.snapshot(from:))
    }

    /// The user's own order, with `name` as the tie-break.
    ///
    /// `sortIndex` alone is not enough: it is assigned from a count at insert
    /// time, so two accounts created in the same seeding pass, or reordered and
    /// then partially edited, can share a value. Without a second key the store
    /// is free to return tied rows in a different order on each fetch, which
    /// shows up as an account list that reshuffles itself while the user
    /// watches. `name` is a plain `String` column, so it is a legal sort key.
    private static let userOrder: [SortDescriptor<AccountRecord>] = [
        SortDescriptor<AccountRecord>(\.sortIndex, order: .forward),
        SortDescriptor<AccountRecord>(\.name, order: .forward)
    ]

    private func fetch(
        _ descriptor: FetchDescriptor<AccountRecord>,
        operation: String
    ) throws -> [AccountRecord] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: operation, underlying: error)
        }
    }
}
