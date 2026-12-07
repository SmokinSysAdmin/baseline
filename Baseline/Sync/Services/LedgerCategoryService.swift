import Foundation

/// Creates, edits, archives and deletes categories.
/// The PowerSync counterpart of `CategoryService`, with the same rules.
struct LedgerCategoryService {

    let writer: LedgerWriter
    var validator = CategoryDraftValidator()

    @discardableResult
    func create(_ draft: CategoryDraft, now: Date = Date()) async throws -> UUID {
        try validate(draft)
        let id = UUID()
        try await writer.write("create category") { tx in
            let stamp = LedgerDateCoding.string(from: now)
            try tx.execute(
                """
                INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system,
                    sort_index, is_archived, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, 0, ?, 0, ?, ?)
                """,
                [id.ledgerText, tx.household, draft.name, draft.kind.rawValue, draft.symbolName,
                 draft.colorHex, draft.sortIndex, stamp, stamp]
            )
        }
        return id
    }

    func update(_ id: UUID, with draft: CategoryDraft) async throws {
        try validate(draft)
        try await writer.write("update category") { tx in
            try tx.requireRow("categories", id, entity: "Category")
            try tx.execute(
                """
                UPDATE categories SET name = ?, kind = ?, symbol_name = ?, color_hex = ?, sort_index = ?
                WHERE id = ? AND household_id = ?
                """,
                [draft.name, draft.kind.rawValue, draft.symbolName, draft.colorHex, draft.sortIndex,
                 id.ledgerText, tx.household]
            )
        }
    }

    func archive(_ id: UUID) async throws {
        try await setArchived(id, isArchived: true)
    }

    func unarchive(_ id: UUID) async throws {
        try await setArchived(id, isArchived: false)
    }

    /// Deletes a category, moving its entries to `destinationID`, or to the
    /// household's Uncategorized category when `nil`. Budget limits on the
    /// category are removed, not moved.
    func delete(_ id: UUID, reassigningTo destinationID: UUID?) async throws {
        try await writer.write("delete category") { tx in
            let isSystem = try tx.connection.getOptional(
                sql: "SELECT is_system FROM categories WHERE id = ? AND household_id = ?",
                parameters: [id.ledgerText, tx.household]
            ) { row in try row.getInt(index: 0) != 0 }
            guard let isSystem else { throw ServiceError.notFound(entity: "Category", id: id) }
            guard !isSystem else {
                throw ServiceError.refused(
                    reason: "This built-in category can’t be deleted. You can rename or hide it instead."
                )
            }

            let destination: String?
            if let destinationID {
                guard destinationID != id else {
                    throw ServiceError.refused(reason: "Choose a different category to move these transactions to.")
                }
                try tx.requireRow("categories", destinationID, entity: "Category")
                destination = destinationID.ledgerText
            } else {
                destination = try tx.ids(
                    "SELECT id FROM categories WHERE household_id = ? AND is_system = 1 ORDER BY sort_index LIMIT 1",
                    [tx.household]
                ).first
            }

            let category = id.ledgerText
            try tx.execute("DELETE FROM budget_limits WHERE category_id = ? AND household_id = ?", [category, tx.household])
            try tx.execute(
                "UPDATE transactions SET category_id = ? WHERE category_id = ? AND household_id = ?",
                [destination, category, tx.household]
            )
            try tx.execute(
                "UPDATE recurring_rules SET category_id = ? WHERE category_id = ? AND household_id = ?",
                [destination, category, tx.household]
            )
            try tx.execute("DELETE FROM categories WHERE id = ? AND household_id = ?", [category, tx.household])
        }
    }

    private func setArchived(_ id: UUID, isArchived: Bool) async throws {
        try await writer.write(isArchived ? "archive category" : "unarchive category") { tx in
            try tx.requireRow("categories", id, entity: "Category")
            try tx.execute(
                "UPDATE categories SET is_archived = ? WHERE id = ? AND household_id = ?",
                [isArchived.ledgerFlag, id.ledgerText, tx.household]
            )
        }
    }

    private func validate(_ draft: CategoryDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }
}
