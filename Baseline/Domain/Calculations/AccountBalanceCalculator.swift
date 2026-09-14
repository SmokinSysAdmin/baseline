import Foundation

/// Computes account balances by folding each account's opening balance with
/// the signed amounts of every transaction posted to it.
///
/// ## Why balances are always computed, never stored
/// See `AccountSnapshot.openingBalance`'s doc comment: this type is the
/// other half of that decision -- the on-demand fold that makes a cached,
/// mutable "running balance" field unnecessary, and therefore removes any
/// possibility of that cache drifting out of sync with the ledger.
struct AccountBalanceCalculator: Sendable {
    init() {}

    /// `account.openingBalance` plus the signed amount of every transaction
    /// whose `accountID` matches `account.id`.
    ///
    /// Transactions with `accountID == nil` -- orphaned because their
    /// account was hard-deleted, or never assigned one at all -- are
    /// deliberately excluded from every per-account balance computed here,
    /// rather than folded into some default account. It is the UI's job to
    /// surface those separately (e.g. an "Unassigned" bucket in a reports
    /// screen) so that money is never dropped from a report without the
    /// user being told where it went; `combinedTotal`/`combinedTotals` below
    /// inherit this exclusion for free, since they are built entirely from
    /// this method's per-account output.
    func balance(of account: AccountSnapshot, transactions: [TransactionSnapshot]) -> Money {
        let matching = transactions.filter { $0.accountID == account.id }
        let delta = Money.sum(matching.map { $0.signedAmount })
        return account.openingBalance + delta
    }

    /// `balance(of:transactions:)` for every account in `accounts`, keyed by
    /// account id.
    ///
    /// An account with zero matching transactions still gets an entry in the
    /// result (equal to its opening balance), so a caller iterating this
    /// dictionary never has to special-case a missing key as ambiguous
    /// between "this account has no transactions" and "this account does
    /// not exist".
    func balances(for accounts: [AccountSnapshot], transactions: [TransactionSnapshot]) -> [UUID: Money] {
        var result: [UUID: Money] = [:]
        for account in accounts {
            result[account.id] = balance(of: account, transactions: transactions)
        }
        return result
    }

    /// The sum of every value in `balances`, ignoring which account each one
    /// came from.
    ///
    /// This is only correct when every balance in `balances` is denominated
    /// in the same currency -- a caller combining accounts that might span
    /// more than one currency should use `combinedTotals` instead, which
    /// keeps currencies separate rather than silently summing unlike units.
    func combinedTotal(balances: [UUID: Money]) -> Money {
        Money.sum(Array(balances.values))
    }

    /// `balances(for:transactions:)`, re-grouped and summed by
    /// `AccountSnapshot.currencyCode` instead of by account id.
    ///
    /// ## The multi-currency hook
    /// Phase 1 of this app performs no foreign-exchange conversion, so there
    /// is no exchange rate available to fold a EUR balance into a USD total
    /// with. Keeping every currency's total in its own dictionary entry,
    /// keyed by ISO 4217 code, means a mixed-currency user's net worth is
    /// never misreported as a single number that quietly summed unlike
    /// units as if they were interchangeable. This is a deliberate seam left
    /// for a future FX-aware Phase 2 to fill in with a real conversion step,
    /// not an oversight in this calculator.
    func combinedTotals(for accounts: [AccountSnapshot], transactions: [TransactionSnapshot]) -> [String: Money] {
        var result: [String: Money] = [:]
        for account in accounts {
            let accountBalance = balance(of: account, transactions: transactions)
            let existing = result[account.currencyCode] ?? .zero
            result[account.currencyCode] = existing + accountBalance
        }
        return result
    }
}
