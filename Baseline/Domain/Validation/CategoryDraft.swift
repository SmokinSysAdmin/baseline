import Foundation

/// The user-editable fields of a budgeting category, before it becomes a
/// persisted `CategoryRecord`.
///
/// ## Assumed shape
/// This is the exact shape `Baseline/Data/Mapping/CategoryMapper.apply` and
/// `Baseline/Data/Services/CategoryService` read. Changing a field name here
/// without updating both is a guaranteed build failure.
struct CategoryDraft: Equatable, Sendable {

    /// User-facing category name, e.g. "Groceries" or "Salary". Validated
    /// non-empty (after trimming) and within `ValidationRules.maxNameLength`
    /// by `CategoryDraftValidator`.
    var name: String

    /// Which `TransactionKind`(s) this category may be applied to; see
    /// `CategoryKind.allows(_:)`. Not itself validated here -- there is no
    /// invalid `CategoryKind` value, since it is a closed enum.
    var kind: CategoryKind

    /// Icon symbol name for list/detail display. Validated non-empty.
    var symbolName: String

    /// Display colour, as a `#RRGGBB` or `#RRGGBBAA` hex string. Validated
    /// by `CategoryDraftValidator`.
    var colorHex: String

    /// User-controlled manual ordering within category lists. Lower sorts
    /// first. Not range-validated.
    var sortIndex: Int

    init(
        name: String,
        kind: CategoryKind,
        symbolName: String,
        colorHex: String,
        sortIndex: Int = 0
    ) {
        self.name = name
        self.kind = kind
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
    }
}
