import Foundation

/// An immutable, denormalized snapshot of a financial account (a wallet,
/// checking account, or card), decoupled from SwiftData so calculators and
/// view models can construct and compare account data without touching the
/// persistence stack. See `TransactionSnapshot`'s doc comment for the full
/// rationale behind the snapshot pattern used throughout this directory.
struct AccountSnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// User-facing account name, e.g. "Checking" or "Visa".
    let name: String

    /// Whether this account behaves like cash or like a card, for display
    /// and default-icon purposes.
    let kind: AccountKind

    /// The balance the account is presumed to hold before any transaction
    /// snapshot's history is folded in. Balances are always computed on
    /// demand from `openingBalance` plus every transaction's
    /// `signedAmount`, never stored as a running total, so there is no
    /// "did we forget to update the cached balance" bug class.
    let openingBalance: Money

    /// ISO 4217 currency code this account's balances are denominated in.
    let currencyCode: String

    /// Icon symbol name for list/detail display.
    let symbolName: String

    /// Display color, as a hex string.
    let colorHex: String

    /// User-controlled manual ordering within account lists. Lower sorts
    /// first.
    let sortIndex: Int

    /// `true` once the user archives this account. Archived accounts are
    /// excluded from new-transaction pickers but remain visible in historical
    /// reports so past entries are never orphaned from their account name.
    let isArchived: Bool

    init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        openingBalance: Money = .zero,
        currencyCode: String = "USD",
        symbolName: String = "",
        colorHex: String = "",
        sortIndex: Int = 0,
        isArchived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isArchived = isArchived
    }
}
