import Foundation
import SwiftData

/// Every write to a transaction goes through here.
///
/// ## Why views never touch `ModelContext`
/// SwiftUI re-evaluates a `body` for reasons the author does not control and
/// cannot enumerate. Any mutation performed in a `body` — or in a view `init`,
/// which is worse — therefore runs an unknown number of times. Funnelling writes
/// through a service means a transaction is created exactly when a method is
/// called, once, from an action closure.
///
/// ## The insert-then-assign ordering
/// `create` inserts the record into the context *before* assigning `account` and
/// `category`. This is not stylistic: the `@Model` types deliberately keep
/// relationships out of their initializers because assigning a relationship on a
/// record the context has not yet adopted is not supported and produces
/// corruption or a crash rather than an error. The order is therefore always:
/// build with scalars → `insert` → assign relationships → `save`.
///
/// ## Time is injected
/// `now` is a parameter with a `Date()` default, which is the one place the house
/// rule permits reading the clock: stamping `createdAt` / `updatedAt`. Nothing
/// else in this type reads the current time, so a test can pin every timestamp.
@MainActor
struct TransactionService {

    private let context: ModelContext
    private let validator: TransactionDraftValidator

    /// - Parameters:
    ///   - context: The container's `mainContext` in the app; an in-memory one
    ///     in tests.
    ///   - validator: Injected so a test can substitute one, though the default
    ///     is what ships.
    init(context: ModelContext, validator: TransactionDraftValidator = TransactionDraftValidator()) {
        self.context = context
        self.validator = validator
    }

    /// Validates `draft`, persists it as a new transaction, and returns its id.
    ///
    /// Throws `ServiceError.validationFailed` before touching the context, so a
    /// rejected draft leaves no partial record behind.
    @discardableResult
    func create(_ draft: TransactionDraft, now: Date = Date()) throws -> UUID {
        try validate(draft)

        let record = TransactionRecord()
        context.insert(record)
        TransactionMapper.apply(draft, to: record)
        try assignRelationships(from: draft, to: record)
        record.createdAt = now
        record.updatedAt = now

        try context.saveOrThrow(operation: "create transaction")
        return record.id
    }

    /// Validates `draft` and applies it to the existing transaction `id`.
    ///
    /// `createdAt` is never rewritten — it records when the user first entered
    /// this transaction, and an edit does not change that.
    func update(_ id: UUID, with draft: TransactionDraft, now: Date = Date()) throws {
        try validate(draft)

        let record = try transaction(id)
        TransactionMapper.apply(draft, to: record)
        try assignRelationships(from: draft, to: record)
        record.updatedAt = now

        try context.saveOrThrow(operation: "update transaction")
    }

    /// Deletes the transaction `id`.
    ///
    /// A hard delete is right here, unlike for accounts and categories: a
    /// transaction is a leaf. Nothing references it — `originRuleID` is a plain
    /// `UUID?` column rather than a relationship precisely so that deleting a
    /// posted transaction cannot damage the rule that produced it. The rule's
    /// `occurrenceIndex` has already advanced, so the occurrence is simply not
    /// re-posted; a user who deletes a posted bill wanted it gone, not
    /// resurrected on the next foreground pass.
    func delete(_ id: UUID) throws {
        let record = try transaction(id)
        context.delete(record)
        try context.saveOrThrow(operation: "delete transaction")
    }

    // MARK: - Private

    private func validate(_ draft: TransactionDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else {
            throw ServiceError.validationFailed(errors)
        }
    }

    /// Resolves the draft's optional account and category ids to records and
    /// assigns them, then denormalizes the currency.
    ///
    /// ## Why a missing id clears rather than throws
    /// `draft.accountID == nil` means the user chose no account, which is a
    /// legal state the whole data layer already handles (see
    /// `TransactionMapper`'s note on `nil` relationships). An id that is present
    /// but resolves to nothing is different — that is a stale reference, and it
    /// throws `notFound` so the user is told rather than having their choice
    /// silently dropped.
    ///
    /// ## Why currency is copied from the account
    /// A transaction is always denominated in its account's currency; there is no
    /// separate currency control on the form. Copying the code onto the
    /// transaction means a report can total a currency without traversing a
    /// relationship — which `RecordPredicates` forbids in a query and which would
    /// be a per-row fault here. With no account, the record keeps the currency it
    /// already had.
    private func assignRelationships(from draft: TransactionDraft, to record: TransactionRecord) throws {
        if let accountID = draft.accountID {
            let account = try self.account(accountID)
            record.account = account
            record.currencyCode = account.currencyCode
        } else {
            record.account = nil
        }

        if let categoryID = draft.categoryID {
            record.category = try category(categoryID)
        } else {
            record.category = nil
        }
    }

    private func transaction(_ id: UUID) throws -> TransactionRecord {
        var descriptor = FetchDescriptor<TransactionRecord>(
            predicate: RecordPredicates.transaction(id: id)
        )
        descriptor.fetchLimit = 1
        let records: [TransactionRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "transaction by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: "Transaction", id: id)
        }
        return record
    }

    private func account(_ id: UUID) throws -> AccountRecord {
        var descriptor = FetchDescriptor<AccountRecord>(predicate: RecordPredicates.account(id: id))
        descriptor.fetchLimit = 1
        let records: [AccountRecord]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "account by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: "Account", id: id)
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
