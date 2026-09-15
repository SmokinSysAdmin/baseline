import Foundation
import SwiftData

/// Converts between `TransactionRecord` (storage) and `TransactionSnapshot`
/// (domain), denormalizing the related account and category onto the snapshot.
///
/// ## Why the snapshot is denormalized
/// `TransactionSnapshot` carries `accountName`, `categoryName`,
/// `categorySymbolName` and `categoryColorHex` as plain `String`s rather than a
/// reference to a category. Three reasons, in order of importance:
///
/// 1. **A row can render from one value.** A transaction list cell needs the
///    category's name, glyph and colour. If the snapshot held only
///    `categoryID`, every cell would have to look that ID up, which means
///    either a dictionary threaded through the whole view tree or — far worse —
///    touching the `ModelContext` from a view body.
/// 2. **Traversing a relationship inside a query is forbidden.** See
///    `RecordPredicates`: `$0.category?.name == …` compiles and is a known
///    source of runtime traps. Names are resolved here, in Swift, after the
///    fetch.
/// 3. **The snapshot stays `Sendable` and immutable.** A `@Model` reference
///    inside it would not be.
///
/// ## nil relationships are expected, not exceptional
/// Both `account` and `category` are optional, and a `nil` is a *normal*
/// steady state rather than corruption. `AccountRecord → TransactionRecord` and
/// `CategoryRecord → TransactionRecord` are both `.nullify`, so the moment the
/// user hard-deletes a category every transaction that used it legitimately has
/// `category == nil`. The mapping therefore substitutes a display name and
/// keeps the row: **money must never disappear from a total because the label
/// on it was deleted.** A `nil` category becomes
/// `CategoryMapper.uncategorizedName`; a `nil` account becomes
/// `AccountMapper.unassignedAccountName`. `categoryID` and `accountID` stay
/// `nil` so downstream code can still tell "unlabelled" apart from "labelled",
/// which is exactly what `BudgetProgressCalculator` relies on when it skips
/// limits with a `nil` `categoryID`.
struct TransactionMapper {

    /// Reads a record into an immutable snapshot, resolving the related names.
    static func snapshot(from record: TransactionRecord) -> TransactionSnapshot {
        let account = record.account
        let category = record.category
        return TransactionSnapshot(
            id: record.id,
            amount: Money(minorUnits: record.amountMinorUnits),
            kind: record.kind,
            date: record.date,
            note: record.note,
            payee: record.payee,
            accountID: account?.id,
            accountName: account?.name ?? AccountMapper.unassignedAccountName,
            categoryID: category?.id,
            categoryName: category?.name ?? CategoryMapper.uncategorizedName,
            categorySymbolName: category?.symbolName ?? CategoryMapper.uncategorizedSymbolName,
            categoryColorHex: category?.colorHex ?? CategoryMapper.uncategorizedColorHex,
            currencyCode: record.currencyCode,
            originRuleID: record.originRuleID
        )
    }

    /// Maps a whole fetch result, preserving the fetch's order.
    static func snapshots(from records: [TransactionRecord]) -> [TransactionSnapshot] {
        records.map(snapshot(from:))
    }

    /// Copies the scalar, user-editable fields of `draft` onto `record`.
    ///
    /// ## What this deliberately does not touch
    /// * **Relationships.** `account` and `category` are resolved from
    ///   `draft.accountID` / `draft.categoryID` by `TransactionService`, which
    ///   must insert the record into the context *before* assigning them (the
    ///   `@Model` types document that constraint: relationships are not init
    ///   parameters, and assigning one to an un-inserted record is unsupported).
    ///   Keeping that ordering entirely inside the service means this function
    ///   is safe to call in either order.
    /// * **`currencyCode`.** Denormalized from the resolved account by the
    ///   service, not chosen on the form — a transaction is always in its
    ///   account's currency.
    /// * **`originRuleID` / `occurrenceKey`.** Only
    ///   `RecurringPostingService` writes those; a hand-entered transaction
    ///   must keep `occurrenceKey == ""` so it never collides with a posted
    ///   occurrence.
    /// * **`createdAt` / `updatedAt`.** Stamped by the service from an injected
    ///   `now`.
    ///
    /// ## Assumed `TransactionDraft` shape
    /// Owned by `Baseline/Domain/Validation`. This is the only place in the
    /// data layer that reads its scalar fields.
    static func apply(_ draft: TransactionDraft, to record: TransactionRecord) {
        record.amountMinorUnits = draft.amount.magnitude.minorUnits
        record.kind = draft.kind
        record.date = draft.date
        record.note = draft.note
        record.payee = draft.payee
    }
}
