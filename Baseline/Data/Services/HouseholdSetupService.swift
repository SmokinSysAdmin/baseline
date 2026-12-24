import Foundation

/// Saves the choices made in first-run setup: the household's accounts and
/// categories, in one write transaction.
///
/// ## Why one transaction
/// A household with at least one account is a household whose setup is done.
/// Writing the accounts and categories together means setup is either wholly
/// saved or not at all, so closing the app halfway simply shows setup again,
/// with nothing duplicated.
struct HouseholdSetupService {

    let writer: LedgerWriter
    var accountValidator = AccountDraftValidator()
    var categoryValidator = CategoryDraftValidator()

    /// - Parameters:
    ///   - startingAmounts: What's in each envelope today, by lower-cased
    ///     category name; saved as starting amounts counting from `asOf`.
    ///     Income categories have no envelope and are skipped.
    ///   - asOf: The day the amounts count from, `yyyy-MM-dd`.
    func complete(
        accounts: [AccountDraft], categories: [CategoryDraft],
        startingAmounts: [String: Int] = [:], asOf: String? = nil, now: Date = Date()
    ) async throws {
        guard !accounts.isEmpty else {
            throw ServiceError.refused(reason: "Add at least one account to start.")
        }
        let errors = accounts.flatMap(accountValidator.validate) + categories.flatMap(categoryValidator.validate)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
        guard startingAmounts.values.allSatisfy({ abs($0) <= ValidationRules.maxAmountMinorUnits }) else {
            throw ServiceError.refused(reason: "One of the envelope amounts is too large.")
        }

        try await writer.write("finish household setup") { tx in
            // Setup that already finished on another phone, or earlier on this
            // one, must not add a second set.
            let existing = try tx.ids("SELECT id FROM accounts WHERE household_id = ? LIMIT 1", [tx.household])
            guard existing.isEmpty else {
                throw ServiceError.refused(reason: "This household is already set up.")
            }
            let stamp = LedgerDateCoding.string(from: now)
            for (index, account) in accounts.enumerated() {
                try tx.execute(
                    """
                    INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                        symbol_name, color_hex, sort_index, is_archived, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                    """,
                    [UUID().ledgerText, tx.household, account.name, account.kind.rawValue,
                     account.openingBalance.minorUnits, account.currencyCode, account.symbolName, account.colorHex,
                     index, stamp, stamp]
                )
            }
            for category in categories {
                let categoryID = UUID()
                try tx.execute(
                    """
                    INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system,
                        sort_index, is_archived, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, 0, ?, 0, ?, ?)
                    """,
                    [categoryID.ledgerText, tx.household, category.name, category.kind.rawValue, category.symbolName,
                     category.colorHex, category.sortIndex, stamp, stamp]
                )
                let key = category.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if category.kind != .income, let asOf, let amount = startingAmounts[key] {
                    try tx.execute(
                        """
                        INSERT INTO envelope_entries (id, household_id, category_id, kind, amount_minor_units, as_of,
                            occurred_at)
                        VALUES (?, ?, ?, 'start', ?, ?, ?)
                        """,
                        [UUID().ledgerText, tx.household, categoryID.ledgerText, amount, asOf, stamp]
                    )
                }
            }
        }
    }
}
