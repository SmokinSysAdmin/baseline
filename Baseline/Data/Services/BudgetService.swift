import Foundation
import SwiftData

/// Every write to a budget and to its per-category limits goes through here.
///
/// ## Why limits are managed one row at a time
/// `BudgetMapper.apply` deliberately ignores the `limits` relationship, and this
/// service exposes `setLimit` / `removeLimit` instead of taking an array of
/// limits on the draft. Two reasons:
///
/// 1. **A name edit must not be able to destroy limits.** If a draft carried the
///    full limit set, any code path that built a draft from a partially loaded
///    screen and saved it would wipe the limits that were not represented. Saving
///    a budget's name is the single most common budget edit; it should be
///    incapable of touching amounts.
/// 2. **`BudgetRecord → BudgetLimitRecord` is `.cascade`.** Rebuilding the set on
///    every save would mean deleting and re-inserting rows, which churns
///    identities that `BudgetLimitSnapshot.id` exposes to the UI, breaking list
///    animations and any selection the user had.
///
/// The cascade rule does mean deleting a budget correctly takes its limits with
/// it, which is right: a limit has no meaning outside its budget.
///
/// See `TransactionService` for why views never touch `ModelContext` and for the
/// insert-then-assign ordering, which `setLimit` follows when it creates a row.
@MainActor
struct BudgetService {

    private let context: ModelContext
    private let validator: BudgetDraftValidator

    init(context: ModelContext, validator: BudgetDraftValidator = BudgetDraftValidator()) {
        self.context = context
        self.validator = validator
    }

    /// Validates `draft`, persists it as a new budget, and returns its id.
    ///
    /// The budget starts with no per-category limits; the editor adds them with
    /// `setLimit` as the user fills the form in.
    @discardableResult
    func create(_ draft: BudgetDraft, now: Date = Date()) throws -> UUID {
        try validate(draft)

        let record = BudgetRecord()
        context.insert(record)
        BudgetMapper.apply(draft, to: record)
        record.createdAt = now

        try context.saveOrThrow(operation: "create budget")
        return record.id
    }

    /// Validates `draft` and applies it to the existing budget `id`. Limits are
    /// left untouched.
    func update(_ id: UUID, with draft: BudgetDraft) throws {
        try validate(draft)
        let record = try budget(id)
        BudgetMapper.apply(draft, to: record)
        try context.saveOrThrow(operation: "update budget")
    }

    /// Deletes the budget and, by the schema's `.cascade` rule, its limits.
    ///
    /// No strategy parameter and no archive path, unlike accounts and categories:
    /// a budget references money but does not own any. Deleting one destroys a
    /// plan, not a record of spending, and every transaction it was measuring is
    /// untouched.
    func delete(_ id: UUID) throws {
        let record = try budget(id)
        context.delete(record)
        try context.saveOrThrow(operation: "delete budget")
    }

    /// Switches a budget on or off without deleting it.
    ///
    /// `isActive` is what `BudgetRepository.active()` filters on; it means "the
    /// user has this budget switched on", which is a different question from
    /// "does it apply to the month on screen" — that one is
    /// `BudgetSnapshot.isActive(in:)`.
    func setActive(_ id: UUID, isActive: Bool) throws {
        let record = try budget(id)
        record.isActive = isActive
        try context.saveOrThrow(operation: "set budget active")
    }

    // MARK: - Limits

    /// Sets the limit for one category in one budget, creating the row if the
    /// category has no limit yet and updating it in place if it does.
    ///
    /// Upsert rather than insert, because the editor calls this every time the
    /// user changes an amount. Inserting unconditionally would leave a budget with
    /// several limits for the same category, which nothing in the schema forbids
    /// and which `BudgetProgressCalculator` would render as duplicate rows whose
    /// amounts both counted toward the derived total.
    ///
    /// The limit's magnitude is stored: a limit is a ceiling, and a negative
    /// ceiling has no meaning.
    func setLimit(budgetID: UUID, categoryID: UUID, limit: Money) throws {
        let budgetRecord = try budget(budgetID)

        if let existing = budgetRecord.limitsList.first(where: { $0.category?.id == categoryID }) {
            existing.limitMinorUnits = limit.magnitude.minorUnits
        } else {
            let categoryRecord = try category(categoryID)
            let record = BudgetLimitRecord()
            // Insert before assigning either relationship — see
            // `TransactionService`'s note on the insert-then-assign ordering.
            context.insert(record)
            record.limitMinorUnits = limit.magnitude.minorUnits
            record.sortIndex = budgetRecord.limitsList.count
            record.budget = budgetRecord
            record.category = categoryRecord
        }

        try context.saveOrThrow(operation: "set budget limit")
    }

    /// Removes the limit for one category in one budget.
    ///
    /// Silently does nothing if there is no such limit: the caller is a toggle or
    /// a swipe-to-delete whose intent is "this category should have no limit", and
    /// that intent is already satisfied.
    func removeLimit(budgetID: UUID, categoryID: UUID) throws {
        let budgetRecord = try budget(budgetID)
        let matches = budgetRecord.limitsList.filter { $0.category?.id == categoryID }
        guard !matches.isEmpty else { return }
        for limit in matches {
            context.delete(limit)
        }
        try context.saveOrThrow(operation: "remove budget limit")
    }

    /// Deletes every limit in the budget whose category has gone away.
    ///
    /// `CategoryService.delete` already cleans these up at the moment of deletion,
    /// so in a healthy store this finds nothing. It exists for stores written by
    /// an earlier build, or a future CloudKit merge where a category deleted on
    /// one device arrives before its limits are cleaned up on another. Returns how
    /// many rows were removed so a caller can decide whether to bother saying so.
    @discardableResult
    func pruneOrphanedLimits(budgetID: UUID) throws -> Int {
        let budgetRecord = try budget(budgetID)
        let orphans = budgetRecord.limitsList.filter { $0.category == nil }
        guard !orphans.isEmpty else { return 0 }
        for limit in orphans {
            context.delete(limit)
        }
        try context.saveOrThrow(operation: "prune orphaned budget limits")
        return orphans.count
    }

    // MARK: - Private

    private func validate(_ draft: BudgetDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else {
            throw ServiceError.validationFailed(errors)
        }
    }

    private func budget(_ id: UUID) throws -> BudgetRecord {
        var descriptor = FetchDescriptor<BudgetRecord>(predicate: RecordPredicates.budget(id: id))
        descriptor.fetchLimit = 1
        let records: [BudgetRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "budget by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: "Budget", id: id)
        }
        return record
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
