import Foundation

/// The user-editable fields of a transaction, before it becomes a persisted
/// `TransactionRecord`.
///
/// ## Amount is a magnitude, never signed
/// `amount` follows `Money`'s own sign convention: it is always the
/// non-negative size of the entry, and `kind` alone carries direction
/// (`.expense` vs. `.income`). This mirrors the persisted schema, where
/// `TransactionRecord.amountMinorUnits` is likewise a magnitude -- see
/// `Money`'s doc comment for why a signed amount is never allowed to exist
/// on this type.
///
/// ## Relationships are optional ids, not resolved records
/// `accountID` and `categoryID` are plain `UUID?`, not references to any
/// persisted record. A draft has to be constructible and comparable in the
/// domain layer, which never imports SwiftData; resolving these ids into
/// `AccountRecord` / `CategoryRecord` is `Baseline/Data/Services/
/// TransactionService`'s job, after this draft has already passed
/// validation.
///
/// ## Assumed shape
/// This is the exact shape `Baseline/Data/Mapping/TransactionMapper.apply`
/// and `Baseline/Data/Services/TransactionService` read. Changing a field
/// name here without updating both is a guaranteed build failure.
struct TransactionDraft: Equatable, Sendable {

    /// The entry's magnitude. Validated as strictly positive by
    /// `TransactionDraftValidator` -- a zero-amount transaction records
    /// nothing and is never meaningful.
    var amount: Money

    /// Whether this entry is money leaving (`.expense`) or arriving
    /// (`.income`) the user's accounts.
    var kind: TransactionKind

    /// The date this transaction happened, or is scheduled to happen.
    var date: Date

    /// A free-text memo the user attaches to this entry.
    var note: String

    /// Who was paid, or who paid the user, e.g. "Whole Foods" or "Employer".
    var payee: String

    /// The account this entry belongs to, or `nil` if the user has not (or
    /// will not) assign one. Required by `TransactionDraftValidator`.
    var accountID: UUID?

    /// The category this entry is tagged with, or `nil` if uncategorized.
    /// Required by `TransactionDraftValidator`.
    var categoryID: UUID?

    init(
        amount: Money,
        kind: TransactionKind,
        date: Date,
        note: String = "",
        payee: String = "",
        accountID: UUID? = nil,
        categoryID: UUID? = nil
    ) {
        self.amount = amount
        self.kind = kind
        self.date = date
        self.note = note
        self.payee = payee
        self.accountID = accountID
        self.categoryID = categoryID
    }
}
