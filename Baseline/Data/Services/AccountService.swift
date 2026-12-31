import Foundation

/// What happens to an account's transactions when the account is deleted.
enum AccountDeleteStrategy {
    /// Move them, and any recurring rules, to another account.
    case reassign(to: UUID)
    /// Delete them; recurring rules lose their account instead.
    case deleteTransactions
}

/// Creates, edits, archives and deletes accounts.
/// Every write is one PowerSync transaction scoped to the household.
struct AccountService {

    let writer: LedgerWriter
    var validator = AccountDraftValidator()

    @discardableResult
    func create(_ draft: AccountDraft, now: Date = Date()) async throws -> UUID {
        try validate(draft)
        let id = UUID()
        try await writer.write("create account") { tx in
            let stamp = LedgerDateCoding.string(from: now)
            try tx.execute(
                """
                INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                    symbol_name, color_hex, sort_index, is_archived, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                """,
                [id.ledgerText, tx.household, draft.name, draft.kind.rawValue, draft.openingBalance.minorUnits,
                 draft.currencyCode, draft.symbolName, draft.colorHex, draft.sortIndex, stamp, stamp]
            )
        }
        return id
    }

    func update(_ id: UUID, with draft: AccountDraft) async throws {
        try validate(draft)
        try await writer.write("update account") { tx in
            try tx.requireRow("accounts", id, entity: "Account")
            try tx.execute(
                """
                UPDATE accounts SET name = ?, kind = ?, opening_balance_minor_units = ?, currency_code = ?,
                    symbol_name = ?, color_hex = ?, sort_index = ?
                WHERE id = ? AND household_id = ?
                """,
                [draft.name, draft.kind.rawValue, draft.openingBalance.minorUnits, draft.currencyCode,
                 draft.symbolName, draft.colorHex, draft.sortIndex, id.ledgerText, tx.household]
            )
        }
    }

    func archive(_ id: UUID) async throws {
        try await setArchived(id, isArchived: true)
    }

    func unarchive(_ id: UUID) async throws {
        try await setArchived(id, isArchived: false)
    }

    func delete(_ id: UUID, strategy: AccountDeleteStrategy) async throws {
        try await writer.write("delete account") { tx in
            try tx.requireRow("accounts", id, entity: "Account")
            let account = id.ledgerText
            switch strategy {
            case .reassign(let destinationID):
                guard destinationID != id else {
                    throw ServiceError.refused(reason: "Choose a different account to move these transactions to.")
                }
                // The destination may be in another currency; the copy on each
                // transaction has to follow, or a total would mix currencies.
                let currency = try tx.accountCurrency(destinationID)
                try tx.execute(
                    "UPDATE transactions SET account_id = ?, currency_code = ? WHERE account_id = ? AND household_id = ?",
                    [destinationID.ledgerText, currency, account, tx.household]
                )
                try tx.execute(
                    "UPDATE recurring_rules SET account_id = ? WHERE account_id = ? AND household_id = ?",
                    [destinationID.ledgerText, account, tx.household]
                )
            case .deleteTransactions:
                try tx.execute("DELETE FROM transactions WHERE account_id = ? AND household_id = ?", [account, tx.household])
                try tx.execute(
                    "UPDATE recurring_rules SET account_id = NULL WHERE account_id = ? AND household_id = ?",
                    [account, tx.household]
                )
            }
            try tx.execute("DELETE FROM accounts WHERE id = ? AND household_id = ?", [account, tx.household])
        }
    }

    private func setArchived(_ id: UUID, isArchived: Bool) async throws {
        try await writer.write(isArchived ? "archive account" : "unarchive account") { tx in
            try tx.requireRow("accounts", id, entity: "Account")
            try tx.execute(
                "UPDATE accounts SET is_archived = ? WHERE id = ? AND household_id = ?",
                [isArchived.ledgerFlag, id.ledgerText, tx.household]
            )
        }
    }

    private func validate(_ draft: AccountDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }
}
