import Foundation
import SwiftData

/// Converts `BudgetRecord` / `BudgetLimitRecord` into the domain's
/// `BudgetSnapshot` / `BudgetLimitSnapshot`.
///
/// ## Month storage
/// The record stores a budget's window as four plain `Int`s
/// (`startYear`/`startMonth`, optional `endYear`/`endMonth`) because the
/// dumb-record policy limits stored properties to primitives. The domain wants
/// `MonthKey`, which knows how to compare months and produce a `DateRange`.
/// That widening happens here. The end month is only produced when *both*
/// halves are present: a record with a year but no month is meaningless, and
/// treating it as "January of that year" would silently shorten the budget, so
/// it is read as "no end month" instead.
///
/// ## Limits are denormalized like transactions are
/// `BudgetLimitSnapshot` carries the category's name, glyph and colour so a
/// budget row renders without a second lookup, and carries `categoryID` as an
/// optional. A `nil` `categoryID` is the expected residue of a hard-deleted
/// category (`CategoryRecord → BudgetLimitRecord` is `.nullify`), and
/// `BudgetProgressCalculator` filters those out — an amount limit that is not
/// attached to anything cannot be spent against. `CategoryService.delete`
/// removes such limits so they do not accumulate as invisible rows.
struct BudgetMapper {

    /// Reads a budget and its limits into an immutable snapshot.
    ///
    /// Limits are sorted by `sortIndex` here rather than by the store: they
    /// arrive through a to-many relationship, and SwiftData makes no ordering
    /// promise about one. Sorting in Swift is the only way to get a stable
    /// order, and `sortIndex` is a primitive so the comparison is cheap.
    static func snapshot(from record: BudgetRecord) -> BudgetSnapshot {
        let limits = record.limitsList
            .sorted { $0.sortIndex < $1.sortIndex }
            .map(limitSnapshot(from:))
        return BudgetSnapshot(
            id: record.id,
            name: record.name,
            startMonth: MonthKey(year: record.startYear, month: record.startMonth),
            endMonth: endMonth(of: record),
            repeatsMonthly: record.repeatsMonthly,
            totalLimit: record.totalLimitMinorUnits.map(Money.init(minorUnits:)),
            colorHex: record.colorHex,
            isActive: record.isActive,
            limits: limits
        )
    }

    /// Maps a whole fetch result, preserving the fetch's order.
    static func snapshots(from records: [BudgetRecord]) -> [BudgetSnapshot] {
        records.map(snapshot(from:))
    }

    /// Reads one limit row, resolving its category's display fields.
    static func limitSnapshot(from record: BudgetLimitRecord) -> BudgetLimitSnapshot {
        let category = record.category
        return BudgetLimitSnapshot(
            id: record.id,
            limit: Money(minorUnits: record.limitMinorUnits),
            categoryID: category?.id,
            categoryName: category?.name ?? CategoryMapper.uncategorizedName,
            categorySymbolName: category?.symbolName ?? CategoryMapper.uncategorizedSymbolName,
            categoryColorHex: category?.colorHex ?? CategoryMapper.uncategorizedColorHex,
            sortIndex: record.sortIndex
        )
    }

    /// The optional end month, present only when both stored halves are.
    static func endMonth(of record: BudgetRecord) -> MonthKey? {
        guard let year = record.endYear, let month = record.endMonth else { return nil }
        return MonthKey(year: year, month: month)
    }

    /// Copies every user-editable field of `draft` onto `record`.
    ///
    /// Does not touch `id`, `createdAt`, or the `limits` relationship —
    /// per-category limits are managed by `BudgetService.setLimit` /
    /// `removeLimit`, one row at a time, so that editing a budget's name can
    /// never destroy its limits.
    ///
    /// ## Assumed `BudgetDraft` shape
    /// Owned by `Baseline/Domain/Validation`. This is the only place in the
    /// data layer that reads its fields.
    static func apply(_ draft: BudgetDraft, to record: BudgetRecord) {
        record.name = draft.name
        record.startYear = draft.startMonth.year
        record.startMonth = draft.startMonth.month
        record.endYear = draft.endMonth?.year
        record.endMonth = draft.endMonth?.month
        record.repeatsMonthly = draft.repeatsMonthly
        record.totalLimitMinorUnits = draft.totalLimit?.minorUnits
        record.colorHex = draft.colorHex
    }
}
