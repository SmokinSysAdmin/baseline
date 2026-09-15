import Foundation

/// Validates a `BudgetDraft` before it is persisted.
///
/// Returns every failing rule at once, not just the first, so an edit form
/// can highlight every bad field in a single pass. See `ValidationRules
/// .nameErrors(for:)` for why the name check trims before measuring, and see
/// `BudgetLimitDraft`'s doc comment for why `draft.limits` is validated here
/// even though `BudgetService` never reads it when saving the budget's own
/// fields.
struct BudgetDraftValidator {

    init() {}

    func validate(_ draft: BudgetDraft) -> [ValidationError] {
        var errors = ValidationRules.nameErrors(for: draft.name)

        if !ValidationRules.isValidColorHex(draft.colorHex) {
            errors.append(.invalidColorHex)
        }

        // Equal is valid: a budget that starts and ends in the same month is
        // a one-month budget, not an error.
        if let endMonth = draft.endMonth, endMonth < draft.startMonth {
            errors.append(.budgetEndBeforeStart)
        }

        if let totalLimit = draft.totalLimit, totalLimit.isNegative {
            errors.append(.negativeAmount)
        }

        if draft.limits.isEmpty {
            errors.append(.noBudgetLimits)
        }

        let categoryIDs = draft.limits.map(\.categoryID)
        if Set(categoryIDs).count != categoryIDs.count {
            errors.append(.duplicateBudgetLimitCategory)
        }

        // Zero is a deliberate "no spend allowed" envelope and is valid;
        // only a negative limit is rejected.
        if draft.limits.contains(where: { $0.limit.isNegative }) {
            errors.append(.negativeLimit)
        }

        return errors
    }
}
