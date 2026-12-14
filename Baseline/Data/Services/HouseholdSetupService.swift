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

    func complete(accounts: [AccountDraft], categories: [CategoryDraft], now: Date = Date()) async throws {
        guard !accounts.isEmpty else {
            throw ServiceError.refused(reason: "Add at least one account to start.")
        }
        let errors = accounts.flatMap(accountValidator.validate) + categories.flatMap(categoryValidator.validate)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }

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
                try tx.execute(
                    """
                    INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system,
                        sort_index, is_archived, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, 0, ?, 0, ?, ?)
                    """,
                    [UUID().ledgerText, tx.household, category.name, category.kind.rawValue, category.symbolName,
                     category.colorHex, category.sortIndex, stamp, stamp]
                )
            }
        }
    }
}
