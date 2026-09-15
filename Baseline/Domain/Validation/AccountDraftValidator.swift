import Foundation

/// Validates an `AccountDraft` before it is persisted.
///
/// Returns every failing rule at once, not just the first, so an edit form
/// can highlight every bad field in a single pass. See `ValidationRules
/// .nameErrors(for:)` for why the name check trims before measuring, and see
/// `AccountDraft.openingBalance`'s doc comment for why a negative opening
/// balance is accepted rather than rejected here -- that is the one
/// non-obvious rule in this validator.
struct AccountDraftValidator {

    init() {}

    func validate(_ draft: AccountDraft) -> [ValidationError] {
        var errors = ValidationRules.nameErrors(for: draft.name)

        // A negative opening balance is legitimate (a credit card can start
        // already in debt); only an absurd *magnitude*, in either direction,
        // is rejected.
        if draft.openingBalance.magnitude.minorUnits > ValidationRules.maxAmountMinorUnits {
            errors.append(.amountTooLarge)
        }

        if !ValidationRules.isValidCurrencyCode(draft.currencyCode) {
            errors.append(.invalidCurrencyCode)
        }

        if draft.symbolName.isEmpty {
            errors.append(.emptySymbolName)
        }

        if !ValidationRules.isValidColorHex(draft.colorHex) {
            errors.append(.invalidColorHex)
        }

        return errors
    }
}
