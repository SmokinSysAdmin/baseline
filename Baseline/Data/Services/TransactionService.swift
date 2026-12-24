import Foundation

/// Creates, edits and deletes transactions in the household ledger.
struct TransactionService {

    let writer: LedgerWriter
    var validator = TransactionDraftValidator()

    @discardableResult
    func create(_ draft: TransactionDraft, now: Date = Date()) async throws -> UUID {
        try validate(draft)
        let id = UUID()
        try await writer.write("create transaction") { tx in
            // An entry follows its account's currency; without an account it
            // keeps the default.
            let currency = try draft.accountID.map(tx.accountCurrency) ?? "USD"
            if let categoryID = draft.categoryID {
                try tx.requireRow("categories", categoryID, entity: "Category")
            }
            let stamp = LedgerDateCoding.string(from: now)
            try tx.execute(
                """
                INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee,
                    currency_code, origin_rule_id, occurrence_key, account_id, category_id, is_reconciled,
                    created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, '', ?, ?, 1, ?, ?)
                """,
                [id.ledgerText, tx.household, draft.amount.magnitude.minorUnits, draft.kind.rawValue,
                 LedgerDateCoding.string(from: draft.date), draft.note, draft.payee, currency,
                 draft.accountID?.ledgerText, draft.categoryID?.ledgerText, stamp, stamp]
            )
        }
        return id
    }

    func update(_ id: UUID, with draft: TransactionDraft, now: Date = Date()) async throws {
        try validate(draft)
        try await writer.write("update transaction") { tx in
            try tx.requireRow("transactions", id, entity: "Transaction")
            if let categoryID = draft.categoryID {
                try tx.requireRow("categories", categoryID, entity: "Category")
            }
            try tx.execute(
                """
                UPDATE transactions SET amount_minor_units = ?, kind = ?, date = ?, note = ?, payee = ?,
                    account_id = ?, category_id = ?, updated_at = ?,
                    transfer_peer_id = CASE WHEN ? THEN transfer_peer_id ELSE NULL END
                WHERE id = ? AND household_id = ?
                """,
                [draft.amount.magnitude.minorUnits, draft.kind.rawValue, LedgerDateCoding.string(from: draft.date),
                 draft.note, draft.payee, draft.accountID?.ledgerText, draft.categoryID?.ledgerText,
                 LedgerDateCoding.string(from: now), draft.kind.isTransfer ? 1 : 0, id.ledgerText, tx.household]
            )
            if let accountID = draft.accountID {
                try tx.execute(
                    "UPDATE transactions SET currency_code = ? WHERE id = ? AND household_id = ?",
                    [try tx.accountCurrency(accountID), id.ledgerText, tx.household]
                )
            }
        }
    }

    func delete(_ id: UUID) async throws {
        try await writer.write("delete transaction") { tx in
            try tx.requireRow("transactions", id, entity: "Transaction")
            try tx.execute("DELETE FROM transactions WHERE id = ? AND household_id = ?", [id.ledgerText, tx.household])
        }
    }

    /// Marks lines as reconciled (checked against the bank) or not, in one
    /// save. Envelopes only count reconciled lines.
    func setReconciled(_ ids: [UUID], _ isReconciled: Bool, now: Date = Date()) async throws {
        guard !ids.isEmpty else { return }
        try await writer.write("mark reconciled") { tx in
            let stamp = LedgerDateCoding.string(from: now)
            for id in ids {
                try tx.execute(
                    "UPDATE transactions SET is_reconciled = ?, updated_at = ? WHERE id = ? AND household_id = ?",
                    [isReconciled.ledgerFlag, stamp, id.ledgerText, tx.household]
                )
            }
        }
    }

    private func validate(_ draft: TransactionDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }
}
