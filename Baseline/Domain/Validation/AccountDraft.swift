import Foundation

/// The user-editable fields of a financial account, before it becomes a
/// persisted `AccountRecord`.
///
/// ## Assumed shape
/// This is the exact shape `Baseline/Data/Mapping/AccountMapper.apply` and
/// `Baseline/Data/Services/AccountService` read. Changing a field name here
/// without updating both is a guaranteed build failure.
struct AccountDraft: Equatable, Sendable {

    /// User-facing account name, e.g. "Checking" or "Visa". Validated
    /// non-empty (after trimming) and within `ValidationRules.maxNameLength`
    /// by `AccountDraftValidator`.
    var name: String

    /// Whether this account behaves like cash or like a card.
    var kind: AccountKind

    /// The balance the account is presumed to hold before any transaction
    /// history is folded in.
    ///
    /// ## This may legitimately be negative
    /// Unlike a transaction's `amount`, `openingBalance` is *not* required to
    /// be non-negative. A credit card account routinely starts life already
    /// owing money -- its opening balance is the statement balance at the
    /// moment the user starts tracking it, which is a debt, not an asset.
    /// `AccountDraftValidator` only rejects a magnitude that is absurdly
    /// large; it never rejects a negative sign.
    var openingBalance: Money

    /// ISO 4217 currency code this account's balances are denominated in.
    /// Validated as exactly three uppercase ASCII letters by
    /// `AccountDraftValidator`.
    var currencyCode: String

    /// Icon symbol name for list/detail display. Validated non-empty.
    var symbolName: String

    /// Display colour, as a `#RRGGBB` or `#RRGGBBAA` hex string. Validated
    /// by `AccountDraftValidator`.
    var colorHex: String

    /// User-controlled manual ordering within account lists. Lower sorts
    /// first. Not range-validated: any `Int` a picker or drag-reorder
    /// produces is acceptable.
    var sortIndex: Int

    init(
        name: String,
        kind: AccountKind,
        openingBalance: Money = .zero,
        currencyCode: String,
        symbolName: String,
        colorHex: String,
        sortIndex: Int = 0
    ) {
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
    }
}
