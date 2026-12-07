import Foundation

/// Creates, edits and deletes budgets and their per-category limits.
/// The PowerSync counterpart of `BudgetService`, with the same rules.
struct LedgerBudgetService {

    let writer: LedgerWriter
    var validator = BudgetDraftValidator()

    @discardableResult
    func create(_ draft: BudgetDraft, now: Date = Date()) async throws -> UUID {
        try validate(draft)
        let id = UUID()
        try await writer.write("create budget") { tx in
            let stamp = LedgerDateCoding.string(from: now)
            try tx.execute(
                """
                INSERT INTO budgets (id, household_id, name, start_year, start_month, end_year, end_month,
                    repeats_monthly, total_limit_minor_units, color_hex, is_active, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
                """,
                ([id.ledgerText, tx.household] as [Sendable?]) + Self.columns(of: draft) + [stamp, stamp]
            )
        }
        return id
    }

    func update(_ id: UUID, with draft: BudgetDraft) async throws {
        try validate(draft)
        try await writer.write("update budget") { tx in
            try tx.requireRow("budgets", id, entity: "Budget")
            try tx.execute(
                """
                UPDATE budgets SET name = ?, start_year = ?, start_month = ?, end_year = ?, end_month = ?,
                    repeats_monthly = ?, total_limit_minor_units = ?, color_hex = ?
                WHERE id = ? AND household_id = ?
                """,
                Self.columns(of: draft) + [id.ledgerText, tx.household]
            )
        }
    }

    func delete(_ id: UUID) async throws {
        try await writer.write("delete budget") { tx in
            try tx.requireRow("budgets", id, entity: "Budget")
            // The server cascades, but the local copy has no foreign keys.
            try tx.execute("DELETE FROM budget_limits WHERE budget_id = ? AND household_id = ?", [id.ledgerText, tx.household])
            try tx.execute("DELETE FROM budgets WHERE id = ? AND household_id = ?", [id.ledgerText, tx.household])
        }
    }

    func setActive(_ id: UUID, isActive: Bool) async throws {
        try await writer.write("set budget active") { tx in
            try tx.requireRow("budgets", id, entity: "Budget")
            try tx.execute(
                "UPDATE budgets SET is_active = ? WHERE id = ? AND household_id = ?",
                [isActive.ledgerFlag, id.ledgerText, tx.household]
            )
        }
    }

    // MARK: - Limits

    func setLimit(budgetID: UUID, categoryID: UUID, limit: Money, now: Date = Date()) async throws {
        try await writer.write("set budget limit") { tx in
            try tx.requireRow("budgets", budgetID, entity: "Budget")
            let budget = budgetID.ledgerText
            let existing = try tx.ids(
                "SELECT id FROM budget_limits WHERE budget_id = ? AND category_id = ? AND household_id = ?",
                [budget, categoryID.ledgerText, tx.household]
            )
            if let limitID = existing.first {
                try tx.execute(
                    "UPDATE budget_limits SET limit_minor_units = ? WHERE id = ?",
                    [limit.magnitude.minorUnits, limitID]
                )
            } else {
                try tx.requireRow("categories", categoryID, entity: "Category")
                let count = try tx.ids(
                    "SELECT id FROM budget_limits WHERE budget_id = ? AND household_id = ?", [budget, tx.household]
                ).count
                let stamp = LedgerDateCoding.string(from: now)
                try tx.execute(
                    """
                    INSERT INTO budget_limits (id, household_id, budget_id, category_id, limit_minor_units,
                        sort_index, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    [UUID().ledgerText, tx.household, budget, categoryID.ledgerText, limit.magnitude.minorUnits,
                     count, stamp, stamp]
                )
            }
        }
    }

    func removeLimit(budgetID: UUID, categoryID: UUID) async throws {
        try await writer.write("remove budget limit") { tx in
            try tx.requireRow("budgets", budgetID, entity: "Budget")
            try tx.execute(
                "DELETE FROM budget_limits WHERE budget_id = ? AND category_id = ? AND household_id = ?",
                [budgetID.ledgerText, categoryID.ledgerText, tx.household]
            )
        }
    }

    /// Removes limits whose category no longer exists, returning how many.
    @discardableResult
    func pruneOrphanedLimits(budgetID: UUID) async throws -> Int {
        try await writer.write("prune orphaned budget limits") { tx in
            try tx.requireRow("budgets", budgetID, entity: "Budget")
            let orphans = try tx.ids(
                """
                SELECT l.id FROM budget_limits l
                LEFT JOIN categories c ON c.id = l.category_id
                WHERE l.budget_id = ? AND l.household_id = ? AND c.id IS NULL
                """,
                [budgetID.ledgerText, tx.household]
            )
            for orphan in orphans {
                try tx.execute("DELETE FROM budget_limits WHERE id = ?", [orphan])
            }
            return orphans.count
        }
    }

    private static func columns(of draft: BudgetDraft) -> [Sendable?] {
        [draft.name, draft.startMonth.year, draft.startMonth.month, draft.endMonth?.year, draft.endMonth?.month,
         draft.repeatsMonthly.ledgerFlag, draft.totalLimit?.minorUnits, draft.colorHex]
    }

    private func validate(_ draft: BudgetDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }
}
