import Foundation
import SwiftData

/// Converts between `AccountRecord` (storage) and `AccountSnapshot` (domain).
///
/// ## Why mapping is a separate, pure type
/// `AccountRecord` is a `@Model` class: reference semantics, lazily faulted
/// relationships, and a lifetime tied to a `ModelContext`. Every calculation in
/// `Baseline/Domain` is written against immutable `Sendable` value types
/// instead, so the boundary between the two has to be crossed *somewhere*.
/// Doing it in one stateless `struct` of `static func`s means the conversion is
/// trivially reviewable, has no place to hide state, and can be exercised from
/// a test with a hand-built record.
///
/// ## Money and enums
/// The record stores minor units as `Int` and the account kind as a raw
/// `String`; the snapshot exposes `Money` and `AccountKind`. Widening happens
/// here and only here, using the record's own computed `kind` bridge (safe in
/// Swift — it is only `#Predicate` that cannot see it).
struct AccountMapper {

    /// The name shown for a transaction whose account relationship is `nil`.
    ///
    /// Lives here rather than in `TransactionMapper` so there is exactly one
    /// spelling of it in the app; `TransactionMapper` reads it from here.
    static let unassignedAccountName = "Unassigned"

    /// Reads a record into an immutable snapshot.
    static func snapshot(from record: AccountRecord) -> AccountSnapshot {
        AccountSnapshot(
            id: record.id,
            name: record.name,
            kind: record.kind,
            openingBalance: Money(minorUnits: record.openingBalanceMinorUnits),
            currencyCode: record.currencyCode,
            symbolName: record.symbolName,
            colorHex: record.colorHex,
            sortIndex: record.sortIndex,
            isArchived: record.isArchived
        )
    }

    /// Maps a whole fetch result, preserving the fetch's order.
    ///
    /// Ordering is *not* re-applied here: the repository asked the store to
    /// sort, and re-sorting in Swift would silently mask a repository that
    /// forgot its `SortDescriptor`.
    static func snapshots(from records: [AccountRecord]) -> [AccountSnapshot] {
        records.map(snapshot(from:))
    }

    /// Copies every user-editable field of `draft` onto `record`.
    ///
    /// ## What this deliberately does not touch
    /// * `id` — identity is assigned once, at insert, and never edited.
    /// * `createdAt` — stamped by the service on create.
    /// * `isArchived` — archiving is its own service operation with its own
    ///   confirmation, not a field on the edit form. If a draft could carry it,
    ///   saving an unrelated edit to an archived account could silently
    ///   unarchive it.
    /// * relationships — an account's transactions are owned by the
    ///   transactions, not by the edit form.
    ///
    /// ## Assumed `AccountDraft` shape
    /// `Baseline/Domain/Validation` owns `AccountDraft`. This function is the
    /// *only* place in the data layer that reads its fields, so if the real
    /// draft spells something differently this is the single spot to fix.
    static func apply(_ draft: AccountDraft, to record: AccountRecord) {
        record.name = draft.name
        record.kind = draft.kind
        record.openingBalanceMinorUnits = draft.openingBalance.minorUnits
        record.currencyCode = draft.currencyCode
        record.symbolName = draft.symbolName
        record.colorHex = draft.colorHex
        record.sortIndex = draft.sortIndex
    }
}
