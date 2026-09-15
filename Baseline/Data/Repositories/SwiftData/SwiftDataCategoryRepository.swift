import Foundation
import SwiftData

/// The real `CategoryRepository`, backed by a `ModelContext`.
///
/// See `SwiftDataTransactionRepository` for why sorts stay on primitive columns
/// and why every fetch is wrapped.
@MainActor
struct SwiftDataCategoryRepository: CategoryRepository {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func all() throws -> [CategorySnapshot] {
        let descriptor = FetchDescriptor<CategoryRecord>(sortBy: Self.userOrder)
        return CategoryMapper.snapshots(from: try fetch(descriptor, operation: "all categories"))
    }

    func unarchived() throws -> [CategorySnapshot] {
        let descriptor = FetchDescriptor<CategoryRecord>(
            predicate: RecordPredicates.unarchivedCategories(),
            sortBy: Self.userOrder
        )
        return CategoryMapper.snapshots(from: try fetch(descriptor, operation: "unarchived categories"))
    }

    func byID(_ id: UUID) throws -> CategorySnapshot? {
        var descriptor = FetchDescriptor<CategoryRecord>(predicate: RecordPredicates.category(id: id))
        descriptor.fetchLimit = 1
        let records = try fetch(descriptor, operation: "category by id")
        return records.first.map(CategoryMapper.snapshot(from:))
    }

    /// The user's own order, with `name` as the tie-break — see
    /// `SwiftDataAccountRepository.userOrder` for why the tie-break is
    /// load-bearing rather than cosmetic.
    ///
    /// Note what is *not* sorted on: `kindRaw`. Grouping a picker into expense
    /// and income sections is a presentation decision made in Swift over the
    /// fetched snapshots, using `CategoryKind.allows(_:)`, and a sort on the raw
    /// string would order it alphabetically ("both", "expense", "income") which
    /// is not the order any screen wants.
    private static let userOrder: [SortDescriptor<CategoryRecord>] = [
        SortDescriptor<CategoryRecord>(\.sortIndex, order: .forward),
        SortDescriptor<CategoryRecord>(\.name, order: .forward)
    ]

    private func fetch(
        _ descriptor: FetchDescriptor<CategoryRecord>,
        operation: String
    ) throws -> [CategoryRecord] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: operation, underlying: error)
        }
    }
}
