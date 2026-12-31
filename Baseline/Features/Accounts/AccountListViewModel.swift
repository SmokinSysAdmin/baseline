import Foundation
import Observation

/// One currency's combined balance, ready to be listed.
///
/// A named value type rather than a `(String, Money)` tuple so it can be
/// `Identifiable` and fed straight to a `ForEach`.
struct CurrencyTotal: Identifiable, Equatable {

    /// ISO 4217 code, which is also the identity: `combinedTotals` is keyed by
    /// code, so a currency can appear at most once.
    let currencyCode: String

    /// Every account's balance in that currency, added together.
    let total: Money

    var id: String { currencyCode }
}

/// The accounts screen's state: the rows, their balances, the per-currency
/// totals, and the outcome of the last archive or delete.
///
/// ## What it owns and what it does not
/// It owns *derivation*, not fetching. Accounts and transactions arrive from the
/// view's `@Query` through ``replaceSnapshots(accounts:transactions:)`` — see
/// `TransactionListView` for the full argument, which applies unchanged here: a
/// view-model-owned fetch would have to be re-run by hand after every archive,
/// edit and delete, and the day one call site forgets, the screen shows a
/// balance that is quietly wrong.
///
/// ## Why the whole ledger is folded here
/// `AccountBalanceCalculator` needs every transaction to compute any balance, so
/// the screen hands over the full list once and this type folds it once for all
/// rows. Balances are never stored on a record, which is what makes a stale
/// running total impossible (see `AccountSnapshot.openingBalance`).
@Observable
@MainActor
final class AccountListViewModel {

    /// Every account, archived ones included, in the user's sort order.
    private(set) var accounts: [AccountSnapshot] = []

    /// Every transaction, needed to fold balances.
    private(set) var transactions: [TransactionSnapshot] = []

    /// Text for an ``ErrorBanner``, or `nil`. Nothing on this screen is fatal: a
    /// failed archive leaves the row exactly as it was, which is a state the
    /// user can see and retry from.
    private(set) var errorMessage: String?

    /// Whether the archived group is expanded. Collapsed by default — archived
    /// accounts are kept for their history, not for daily reading.
    var isShowingArchived = false

    private let calculator = AccountBalanceCalculator()

    init() {}

    // MARK: - Derived state

    /// Every account's balance, keyed by account id. Computed once per read and
    /// shared by the rows and the totals.
    var balances: [UUID: Money] {
        calculator.balances(for: accounts, transactions: transactions)
    }

    /// The accounts a user works with day to day.
    var activeAccounts: [AccountSnapshot] {
        accounts.filter { !$0.isArchived }
    }

    /// The accounts the user has hidden. Still real money, still in the totals.
    var archivedAccounts: [AccountSnapshot] {
        accounts.filter { $0.isArchived }
    }

    /// One total per currency, in code order.
    ///
    /// ## Why this is a list and not a single figure
    /// `AccountBalanceCalculator.combinedTotals(for:transactions:)` returns
    /// `[String: Money]` keyed by ISO 4217 code because Phase 1 does no
    /// foreign-exchange conversion — there is no rate available to fold a EUR
    /// balance into a USD one. Adding them anyway would print a number that is
    /// not any amount of money the user has. So this screen shows a row per
    /// currency and never claims a cross-currency grand total exists. With one
    /// currency in play — the ordinary case — that is exactly one row, and the
    /// header reads like a single balance.
    ///
    /// Archived accounts are **included**, per `AccountRepository`'s rule: an
    /// archived account's balance is still real money, and a net figure that
    /// silently dropped it would be wrong.
    var currencyTotals: [CurrencyTotal] {
        calculator.combinedTotals(for: accounts, transactions: transactions)
            .map { CurrencyTotal(currencyCode: $0.key, total: $0.value) }
            .sorted { $0.currencyCode < $1.currencyCode }
    }

    /// `true` when there are no accounts at all — a first-run state.
    var hasNoAccounts: Bool { accounts.isEmpty }

    /// One account's balance, or zero for an id this screen has not seen.
    ///
    /// Zero rather than `nil`: the row is about to be removed from the list by
    /// the next `@Query` pass anyway, and a missing figure would render as a
    /// blank column in the meantime.
    func balance(for id: UUID) -> Money {
        balances[id] ?? .zero
    }

    /// How many transactions are posted to this account.
    ///
    /// The delete sheet states this number out loud, which is the whole reason
    /// it is computed here rather than left implicit.
    func transactionCount(for id: UUID) -> Int {
        transactions.filter { $0.accountID == id }.count
    }

    /// The accounts a delete could move transactions *to*: everything except the
    /// one being deleted.
    ///
    /// Archived accounts are offered. Archiving stops an account accepting *new*
    /// entries from a picker; it does not make it an invalid home for history,
    /// and excluding them would leave a user whose only other account is
    /// archived with no choice but to destroy their transactions.
    func reassignmentTargets(excluding id: UUID) -> [AccountSnapshot] {
        accounts.filter { $0.id != id }
    }

    // MARK: - Input

    /// Replaces the rows and the ledger they are folded from.
    ///
    /// Cheap and idempotent: assigning equal arrays changes nothing an observer
    /// can see, so this can be called on every body pass.
    func replaceSnapshots(accounts: [AccountSnapshot], transactions: [TransactionSnapshot]) {
        self.accounts = accounts
        self.transactions = transactions
    }

    // MARK: - Actions

    /// Hides the account from pickers, keeping its balance in the totals.
    ///
    /// The list updates because the ledger store changes after the write, not
    /// because anything here edits ``accounts``: mirroring the change locally
    /// would make a failed archive look like it worked.
    func archive(_ id: UUID, using service: AccountService) async {
        await perform(fallback: "Couldn't hide that account. Please try again.") {
            try await service.archive(id)
        }
    }

    /// Reverses ``archive(_:using:)``.
    func unarchive(_ id: UUID, using service: AccountService) async {
        await perform(fallback: "Couldn't restore that account. Please try again.") {
            try await service.unarchive(id)
        }
    }

    /// Permanently removes the account, disposing of its transactions the way
    /// the user chose in ``AccountDeleteSheet``.
    ///
    /// The strategy is a parameter with no default on purpose — the same reason
    /// `AccountService.delete(_:strategy:)` requires one. There is no safe
    /// guess to make about someone's money.
    func delete(_ id: UUID, strategy: AccountDeleteStrategy, using service: AccountService) async {
        await perform(fallback: "Couldn't delete that account. Please try again.") {
            try await service.delete(id, strategy: strategy)
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// Runs a write and routes its failure to the banner. Clears the banner on
    /// success so a fixed problem stops being reported.
    private func perform(fallback: String, _ work: () async throws -> Void) async {
        do {
            try await work()
            errorMessage = nil
        } catch {
            report(error, fallback: fallback)
        }
    }

    /// `ServiceError` already carries copy written for a person, so it wins;
    /// anything else gets the caller's sentence rather than a raw
    /// `localizedDescription`, which is framework jargon and can contain a path.
    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            errorMessage = serviceError.message
        } else {
            errorMessage = fallback
        }
    }
}
