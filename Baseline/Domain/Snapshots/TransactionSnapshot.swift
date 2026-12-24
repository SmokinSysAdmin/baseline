import Foundation

/// An immutable, denormalized snapshot of a single ledger entry.
///
/// ## Why "snapshot", not the persisted model itself
/// Calculators (totals, budget progress, insights) need to read transaction
/// data without ever importing SwiftData, so they stay unit-testable on
/// Linux with no simulator and no persistence stack. `TransactionSnapshot` is
/// the seam: a repository maps a persisted model into this plain value type
/// once, and every downstream calculation, view model, and test operates on
/// this type exclusively. Category and account fields are denormalized
/// (name/symbol/color copied alongside the id) so a calculator never needs a
/// second lookup to render a row, and so a hard-deleted category still
/// leaves behind a readable historical label instead of a dangling id.
///
/// ## Sign convention
/// `amount` is always stored as a non-negative **magnitude** -- the same
/// convention `Money` itself documents. Direction is expressed once, by
/// `kind`, and reintroduced only when a caller actually needs a signed value
/// via `signedAmount`. This removes the "did the user type -50 for an
/// expense, or +50?" ambiguity at the source: the amount field on the entry
/// form only ever collects a magnitude, and `kind` is a separate, explicit
/// choice.
struct TransactionSnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// The entry's magnitude. Defensively re-derived via `.magnitude` in the
    /// initializer so a caller that accidentally passes a negative `Money`
    /// (e.g. from unchecked arithmetic upstream) cannot smuggle a signed
    /// amount past this type's invariant.
    let amount: Money

    /// Whether this entry is money leaving (`.expense`) or arriving
    /// (`.income`) the user's accounts.
    let kind: TransactionKind

    /// The instant this entry is recorded against, for grouping and range
    /// filtering. Time zone/day-boundary interpretation is the caller's
    /// responsibility (see `Calendar.normalizedDayStart(for:)`); this type
    /// stores the raw instant unmodified.
    let date: Date

    /// Free-text memo, empty by default.
    let note: String

    /// Free-text payee/merchant label, empty by default.
    let payee: String

    /// The owning account's id, or `nil` if the account was hard-deleted or
    /// this entry was never assigned one.
    let accountID: UUID?

    /// The owning account's display name, copied at snapshot time so it
    /// survives the account being renamed or deleted later.
    let accountName: String

    /// The category's id, or `nil` if uncategorized or the category was
    /// hard-deleted.
    let categoryID: UUID?

    /// The category's display name at snapshot time.
    let categoryName: String

    /// The category's icon symbol name at snapshot time.
    let categorySymbolName: String

    /// The category's color, as a hex string, at snapshot time.
    let categoryColorHex: String

    /// ISO 4217 currency code this amount is denominated in.
    let currencyCode: String

    /// The recurring rule this entry was auto-posted from, or `nil` for a
    /// manually entered transaction. Used later for idempotent-posting
    /// bookkeeping, not by anything in this file.
    let originRuleID: UUID?

    /// Checked against the bank. Envelopes only count reconciled lines. Manual
    /// entries are reconciled at once; imported lines start unreconciled.
    let isReconciled: Bool

    init(
        id: UUID = UUID(),
        amount: Money,
        kind: TransactionKind,
        date: Date,
        note: String = "",
        payee: String = "",
        accountID: UUID? = nil,
        accountName: String = "",
        categoryID: UUID? = nil,
        categoryName: String = "",
        categorySymbolName: String = "",
        categoryColorHex: String = "",
        currencyCode: String = "USD",
        originRuleID: UUID? = nil,
        isReconciled: Bool = true
    ) {
        self.id = id
        self.amount = amount.magnitude
        self.kind = kind
        self.date = date
        self.note = note
        self.payee = payee
        self.accountID = accountID
        self.accountName = accountName
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.categorySymbolName = categorySymbolName
        self.categoryColorHex = categoryColorHex
        self.currencyCode = currencyCode
        self.originRuleID = originRuleID
        self.isReconciled = isReconciled
    }

    /// `amount`, folded through `kind.sign`: positive for income, negative
    /// for expense. This is the *only* place a `TransactionSnapshot`
    /// produces a signed value -- callers computing running balances or
    /// totals should always fold `signedAmount`, never re-derive the sign
    /// themselves from `kind`.
    var signedAmount: Money {
        Money(minorUnits: amount.minorUnits * kind.sign)
    }
}
