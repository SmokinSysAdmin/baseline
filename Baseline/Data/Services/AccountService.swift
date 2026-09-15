import Foundation
import SwiftData

/// How a hard account delete should dispose of the money that was in it.
///
/// ## Why this is an explicit parameter and not a default
/// `AccountRecord → TransactionRecord` is `.nullify`, so deleting an account
/// with no instruction leaves every one of its transactions alive with
/// `account == nil`. That is not data loss — `TransactionMapper` renders those as
/// "Unassigned" and every total still includes them — but it *is* a decision
/// about the user's money that the app would be making on their behalf, silently,
/// at the moment they are least likely to notice. Requiring a strategy means the
/// confirmation sheet has to ask, and the user's answer is what happens.
enum AccountDeleteStrategy {

    /// Move this account's transactions and recurring rules to another account.
    /// The right default offer when the user is consolidating two accounts.
    case reassign(to: UUID)

    /// Delete this account's transactions along with it. The right offer when the
    /// account was created by mistake and its history is noise.
    case deleteTransactions
}

/// Every write to an account goes through here.
///
/// ## Archive is the primary path; delete is the escape hatch
/// `archive(_:)` is what the UI offers first and what the destructive-looking
/// button should do. An archived account disappears from every picker, so it
/// stops accepting new transactions, while its balance and its history stay in
/// every total — which is what a user who closed a bank account actually wants.
/// It is also reversible, so a mis-tap costs nothing.
///
/// `delete(_:strategy:)` is offered second, behind a confirmation that forces an
/// `AccountDeleteStrategy`, because it is the only operation here that can
/// destroy transactions. Money is never silently orphaned without the user
/// choosing what should happen to it.
///
/// See `TransactionService` for why views never touch `ModelContext` and for the
/// insert-then-assign ordering.
@MainActor
struct AccountService {

    private let context: ModelContext
    private let validator: AccountDraftValidator

    init(context: ModelContext, validator: AccountDraftValidator = AccountDraftValidator()) {
        self.context = context
        self.validator = validator
    }

    /// Validates `draft`, persists it as a new account, and returns its id.
    @discardableResult
    func create(_ draft: AccountDraft, now: Date = Date()) throws -> UUID {
        try validate(draft)

        let record = AccountRecord()
        context.insert(record)
        AccountMapper.apply(draft, to: record)
        record.createdAt = now

        try context.saveOrThrow(operation: "create account")
        return record.id
    }

    /// Validates `draft` and applies it to the existing account `id`.
    func update(_ id: UUID, with draft: AccountDraft) throws {
        try validate(draft)
        let record = try account(id)
        AccountMapper.apply(draft, to: record)
        try context.saveOrThrow(operation: "update account")
    }

    /// Hides the account from pickers while keeping its history in every total.
    func archive(_ id: UUID) throws {
        try setArchived(id, isArchived: true)
    }

    /// Reverses `archive(_:)`. Present because an archive the user cannot undo
    /// in-app would push them toward `delete` instead, which is the one
    /// irreversible operation here.
    func unarchive(_ id: UUID) throws {
        try setArchived(id, isArchived: false)
    }

    /// Permanently removes the account, disposing of its transactions according
    /// to `strategy`.
    ///
    /// Recurring rules follow the transactions: under `.reassign` they are
    /// re-pointed at the destination so the bill keeps being paid from somewhere;
    /// under `.deleteTransactions` their account link is cleared explicitly
    /// rather than left to the `.nullify` rule, so the rule survives, keeps
    /// posting, and shows as "Unassigned" until the user picks a new account. A
    /// rule deleted along with the account would silently stop a recurring bill,
    /// which is a far worse surprise than an unassigned one.
    func delete(_ id: UUID, strategy: AccountDeleteStrategy) throws {
        let record = try account(id)

        switch strategy {
        case .reassign(let destinationID):
            guard destinationID != id else {
                throw ServiceError.refused(
                    reason: "Choose a different account to move these transactions to."
                )
            }
            let destination = try account(destinationID)
            for transaction in record.transactionsList {
                transaction.account = destination
                // The destination may be in another currency; the denormalized
                // code on the transaction has to follow, or a total would mix
                // currencies without saying so.
                transaction.currencyCode = destination.currencyCode
            }
            for rule in record.recurringRulesList {
                rule.account = destination
            }

        case .deleteTransactions:
            for transaction in record.transactionsList {
                context.delete(transaction)
            }
            for rule in record.recurringRulesList {
                rule.account = nil
            }
        }

        context.delete(record)
        try context.saveOrThrow(operation: "delete account")
    }

    // MARK: - Private

    private func validate(_ draft: AccountDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else {
            throw ServiceError.validationFailed(errors)
        }
    }

    private func setArchived(_ id: UUID, isArchived: Bool) throws {
        let record = try account(id)
        record.isArchived = isArchived
        try context.saveOrThrow(operation: isArchived ? "archive account" : "unarchive account")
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
}
