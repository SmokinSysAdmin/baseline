import Foundation

/// Validates a `RecurringRuleDraft` before it is persisted.
///
/// Returns every failing rule at once, not just the first, so an edit form
/// can highlight every bad field in a single pass. See `ValidationRules
/// .nameErrors(for:)` for why the name check trims before measuring.
struct RecurringRuleDraftValidator {

    init() {}

    func validate(_ draft: RecurringRuleDraft) -> [ValidationError] {
        var errors = ValidationRules.nameErrors(for: draft.name)

        if draft.amount.minorUnits <= 0 {
            errors.append(.nonPositiveAmount)
        } else if draft.amount.minorUnits > ValidationRules.maxAmountMinorUnits {
            errors.append(.amountTooLarge)
        }

        // Equal is valid: a rule whose end date is its anchor date posts
        // exactly once.
        if let endDate = draft.endDate, endDate < draft.anchorDate {
            errors.append(.recurringEndBeforeAnchor)
        }

        return errors
    }
}
