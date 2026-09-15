import Foundation

/// Validates a `CategoryDraft` before it is persisted.
///
/// Returns every failing rule at once, not just the first, so an edit form
/// can highlight every bad field in a single pass. See `ValidationRules
/// .nameErrors(for:)` for why the name check trims before measuring.
struct CategoryDraftValidator {

    init() {}

    func validate(_ draft: CategoryDraft) -> [ValidationError] {
        var errors = ValidationRules.nameErrors(for: draft.name)

        if draft.symbolName.isEmpty {
            errors.append(.emptySymbolName)
        }

        if !ValidationRules.isValidColorHex(draft.colorHex) {
            errors.append(.invalidColorHex)
        }

        return errors
    }
}
