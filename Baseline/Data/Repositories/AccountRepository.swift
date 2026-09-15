import Foundation

/// Read access to accounts, expressed only in domain value types.
///
/// See `TransactionRepository` for why this layer exists, why it returns
/// snapshots, and why it is `@MainActor`.
///
/// ## Why `all()` and `unarchived()` are both here
/// They answer genuinely different questions and neither can be derived from
/// the other cheaply enough to justify one method:
///
/// * `unarchived()` is what a *picker* offers. An archived account must not be
///   selectable for a new transaction, or archiving it would achieve nothing.
/// * `all()` is what a *total* is computed from. An archived account's balance
///   is still real money and its historical transactions still belong in
///   reports; archiving hides an account from data entry, it does not erase it.
///   A net-worth figure that silently dropped archived accounts would be wrong.
///
/// Collapsing these into one method with a `Bool` flag was considered and
/// rejected: `accounts(includingArchived: false)` reads identically at both call
/// sites and gives no hint that picking the wrong one changes a displayed total.
///
/// ## Why balances are not computed here
/// No method returns a balance, even though "what is in this account" is the
/// question the accounts screen exists to answer. A balance is opening balance
/// plus the signed sum of the account's transactions, and that is
/// `AccountBalanceCalculator`'s job in the domain layer, fed by this repository
/// and `TransactionRepository`. Computing it down here would mean traversing the
/// `transactions` relationship per account — a per-row fault against the store on
/// a screen that shows every account — and it would put arithmetic over money in
/// a type that cannot be tested without a persistence stack. The split keeps the
/// money maths in the layer that has unit tests for it.
@MainActor
protocol AccountRepository {

    /// Every account, archived ones included, in the user's sort order.
    func all() throws -> [AccountSnapshot]

    /// Accounts the user has not archived, in the user's sort order — the set
    /// offered in pickers.
    func unarchived() throws -> [AccountSnapshot]

    /// The account with this identity, or `nil` if it has been deleted.
    func byID(_ id: UUID) throws -> AccountSnapshot?
}
