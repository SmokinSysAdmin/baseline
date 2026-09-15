import Foundation
import SwiftData

/// Converts between `CategoryRecord` (storage) and `CategorySnapshot` (domain).
///
/// See `AccountMapper` for why mapping is a separate stateless type.
struct CategoryMapper {

    /// The display name used for spend whose category relationship is `nil`,
    /// and the name of the one seeded `isSystem` category.
    ///
    /// ## Why one constant serves both
    /// A transaction can end up with `category == nil` in two ways: the user
    /// never picked one, or the category was hard-deleted and the `.nullify`
    /// delete rule cleared the link. In both cases the money still exists and
    /// still belongs in every total, so it is reported under this name. The
    /// seeded system category uses the same name so that reassigning an
    /// orphaned transaction to it does not change what the user sees — the
    /// label was already "Uncategorized", it just becomes a real row that can
    /// be budgeted against. Two spellings of this string would be a visible
    /// bug, so there is one.
    static let uncategorizedName = "Uncategorized"

    /// The symbol shown for a `nil` category.
    static let uncategorizedSymbolName = "tag.fill"

    /// The colour shown for a `nil` category — a desaturated slate that reads
    /// as "not classified" next to the saturated seeded palette.
    static let uncategorizedColorHex = "#5C6B6E"

    /// Reads a record into an immutable snapshot.
    static func snapshot(from record: CategoryRecord) -> CategorySnapshot {
        CategorySnapshot(
            id: record.id,
            name: record.name,
            kind: record.kind,
            symbolName: record.symbolName,
            colorHex: record.colorHex,
            isSystem: record.isSystem,
            sortIndex: record.sortIndex,
            isArchived: record.isArchived
        )
    }

    /// Maps a whole fetch result, preserving the fetch's order.
    static func snapshots(from records: [CategoryRecord]) -> [CategorySnapshot] {
        records.map(snapshot(from:))
    }

    /// Copies every user-editable field of `draft` onto `record`.
    ///
    /// Does not touch `id`, `createdAt`, `isArchived` or `isSystem`.
    /// `isSystem` in particular is set exactly once, by the seeder: letting an
    /// edit form clear it would let the user delete the fallback category that
    /// `CategoryService.delete` reassigns orphaned transactions to.
    ///
    /// ## Assumed `CategoryDraft` shape
    /// Owned by `Baseline/Domain/Validation`. This is the only place in the
    /// data layer that reads its fields.
    static func apply(_ draft: CategoryDraft, to record: CategoryRecord) {
        record.name = draft.name
        record.kind = draft.kind
        record.symbolName = draft.symbolName
        record.colorHex = draft.colorHex
        record.sortIndex = draft.sortIndex
    }
}
