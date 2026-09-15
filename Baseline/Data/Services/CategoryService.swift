import Foundation
import SwiftData

/// Every write to a category goes through here.
///
/// ## Archive first, delete with a destination
/// As with accounts, `archive(_:)` is the path the UI offers first: it removes
/// the category from every picker while leaving historical transactions labelled,
/// and it is reversible.
///
/// `delete(_:reassigningTo:)` is the destructive path, and it is the more
/// involved of the two because a category is referenced from three places —
/// transactions, recurring rules, and budget limits — all with a `.nullify`
/// delete rule. Left to the store, deleting a category would leave all three
/// dangling, and the third of those is the damaging one (see below).
///
/// See `TransactionService` for why views never touch `ModelContext`.
@MainActor
struct CategoryService {

    private let context: ModelContext
    private let validator: CategoryDraftValidator

    init(context: ModelContext, validator: CategoryDraftValidator = CategoryDraftValidator()) {
        self.context = context
        self.validator = validator
    }

    /// Validates `draft`, persists it as a new category, and returns its id.
    ///
    /// User-created categories are never `isSystem`; only `DataSeeder` sets that
    /// flag, and only on the single fallback category.
    @discardableResult
    func create(_ draft: CategoryDraft, now: Date = Date()) throws -> UUID {
        try validate(draft)

        let record = CategoryRecord()
        context.insert(record)
        CategoryMapper.apply(draft, to: record)
        record.createdAt = now

        try context.saveOrThrow(operation: "create category")
        return record.id
    }

    /// Validates `draft` and applies it to the existing category `id`.
    ///
    /// A system category may be *renamed* and restyled — it is a real row the
    /// user can budget against — it just cannot be deleted.
    func update(_ id: UUID, with draft: CategoryDraft) throws {
        try validate(draft)
        let record = try category(id)
        CategoryMapper.apply(draft, to: record)
        try context.saveOrThrow(operation: "update category")
    }

    /// Hides the category from pickers while leaving past transactions labelled.
    func archive(_ id: UUID) throws {
        try setArchived(id, isArchived: true)
    }

    /// Reverses `archive(_:)`.
    func unarchive(_ id: UUID) throws {
        try setArchived(id, isArchived: false)
    }

    /// Permanently removes the category, moving everything that referenced it to
    /// `destinationID` — or to the seeded system "Uncategorized" category when
    /// `destinationID` is `nil`.
    ///
    /// ## Order of operations, and why budget limits are deleted rather than moved
    /// 1. **Refuse if `isSystem`.** The fallback category is what step 3 reassigns
    ///    *to*; deleting it would remove the app's only safe destination.
    /// 2. **Delete this category's budget limits.** `CategoryRecord →
    ///    BudgetLimitRecord` is `.nullify`, so a plain delete would leave each
    ///    limit alive with `category == nil`. `BudgetProgressCalculator` filters
    ///    those out — a limit attached to nothing cannot be spent against — so
    ///    they become invisible rows that still inflate a budget's implied total
    ///    when one is derived by summing limits, and no screen offers any way to
    ///    remove them. They are deleted rather than re-pointed at the destination
    ///    because re-pointing would produce two limits for the same category in
    ///    the same budget, and nothing in the schema forbids that.
    /// 3. **Re-point transactions and recurring rules.** Money keeps a label and
    ///    recurring bills keep posting into a real category.
    /// 4. **Delete the category, then save once** so the whole disposal is one
    ///    commit: a failure leaves the category and all its references intact
    ///    rather than half-moved.
    func delete(_ id: UUID, reassigningTo destinationID: UUID?) throws {
        let record = try category(id)

        guard !record.isSystem else {
            throw ServiceError.refused(
                reason: "This built-in category can’t be deleted. You can rename or hide it instead."
            )
        }

        let destination = try resolveDestination(destinationID, excluding: id)

        for limit in record.budgetLimitsList {
            context.delete(limit)
        }
        for transaction in record.transactionsList {
            transaction.category = destination
        }
        for rule in record.recurringRulesList {
            rule.category = destination
        }

        context.delete(record)
        try context.saveOrThrow(operation: "delete category")
    }

    // MARK: - Private

    private func validate(_ draft: CategoryDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else {
            throw ServiceError.validationFailed(errors)
        }
    }

    private func setArchived(_ id: UUID, isArchived: Bool) throws {
        let record = try category(id)
        record.isArchived = isArchived
        try context.saveOrThrow(operation: isArchived ? "archive category" : "unarchive category")
    }

    /// The category everything should be moved to.
    ///
    /// An explicit id must resolve, and must not be the category being deleted —
    /// reassigning to itself would leave dangling references the moment the row
    /// went away. With no explicit id, the seeded system category is used.
    ///
    /// Returning `nil` when no system category exists is a deliberate fallback
    /// rather than an error: the store is then simply older than the seeder, or a
    /// user has somehow removed it, and letting the `.nullify` outcome stand means
    /// the transactions survive and display as "Uncategorized" anyway — the same
    /// name, via `CategoryMapper`. Refusing the delete instead would leave the
    /// user permanently unable to remove a category, which is worse.
    private func resolveDestination(_ destinationID: UUID?, excluding id: UUID) throws -> CategoryRecord? {
        if let destinationID {
            guard destinationID != id else {
                throw ServiceError.refused(
                    reason: "Choose a different category to move these transactions to."
                )
            }
            return try category(destinationID)
        }
        return try systemFallbackCategory()
    }

    /// The seeded `isSystem` category, found by scanning all categories.
    ///
    /// Scanned in Swift rather than queried: `RecordPredicates` has no
    /// `isSystem == true` predicate, and per project rule this layer adds none —
    /// the answer is to fetch wider and filter here. The category count is a
    /// couple of dozen, so this is free, and it runs only on a hard delete.
    private func systemFallbackCategory() throws -> CategoryRecord? {
        let descriptor = FetchDescriptor<CategoryRecord>(
            sortBy: [SortDescriptor<CategoryRecord>(\.sortIndex, order: .forward)]
        )
        let records: [CategoryRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "system fallback category", underlying: error)
        }
        return records.first { $0.isSystem }
    }

    private func category(_ id: UUID) throws -> CategoryRecord {
        var descriptor = FetchDescriptor<CategoryRecord>(predicate: RecordPredicates.category(id: id))
        descriptor.fetchLimit = 1
        let records: [CategoryRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "category by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: "Category", id: id)
        }
        return record
    }
}
