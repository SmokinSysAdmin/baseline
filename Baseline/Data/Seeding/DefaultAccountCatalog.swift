import Foundation

/// One row in the first-run account list, as plain values.
struct SeededAccount: Equatable, Sendable {
    let name: String
    let kind: AccountKind
    let currencyCode: String
    let symbolName: String
    let colorHex: String
    let sortIndex: Int
}

/// The accounts a brand-new install starts with.
///
/// ## Why exactly one, and why cash
/// One account, because a transaction needs *an* account before it can be
/// entered and the app should not make the user create one before they can record
/// anything — but two or more would be a guess about their banking that is
/// probably wrong and that they would have to clean up. One is the smallest
/// number that unblocks the first transaction.
///
/// Cash rather than a card, for two reasons. It is the only account kind whose
/// opening balance a user can state from memory without opening another app, and
/// it is the kind that is true for everybody — not everyone has a card they want
/// tracked here, but everyone has a wallet. A seeded card account would also
/// invite the assumption that the app syncs with a bank, which it does not.
///
/// ## Zero opening balance
/// Seeded at zero rather than at a guess. `AccountBalanceCalculator` adds every
/// transaction's signed amount to the opening balance, so a wrong seed value is a
/// permanent, silent offset on every balance the app ever shows. Zero is the only
/// value that is not a claim about the user's money, and the accounts screen can
/// prompt them to set the real figure whenever they are ready.
///
/// ## Currency
/// `"USD"`, matching `AccountRecord`'s own default. Deriving it from the device
/// locale was considered and rejected here: this layer takes no ambient input by
/// design (the same reason every date is injected), and a currency guessed at
/// first launch is exactly the kind of value a traveller's device would get
/// wrong. Changing it is a one-tap edit on the account, and `TransactionService`
/// denormalizes whatever the account says onto every transaction it creates, so
/// correcting it early costs nothing.
enum DefaultAccountCatalog {

    /// The single seeded cash account.
    ///
    /// The glyph and colour match `AccountRecord`'s stored defaults, so the seeded
    /// row and a hand-created one look like the same kind of thing rather than
    /// like two different generations of the app.
    static let cashWallet = SeededAccount(
        name: "Cash",
        kind: .cash,
        currencyCode: "USD",
        symbolName: "banknote.fill",
        colorHex: "#0F5257",
        sortIndex: 0
    )

    /// Everything the seeder inserts, in insertion order.
    ///
    /// A single-element array rather than a bare value so `DataSeeder` treats
    /// accounts and categories identically, and so adding a second seeded account
    /// later is a change to this list and nothing else.
    static let all: [SeededAccount] = [cashWallet]
}
