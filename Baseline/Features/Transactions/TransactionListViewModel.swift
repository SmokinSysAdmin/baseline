import Foundation
import Observation

/// The ledger screen's state: the filter the user has set, the rows it is
/// currently looking at, and any failure worth telling them about.
///
/// ## What this type owns, and what it deliberately does not
/// It owns **filter state and derivation**. It does not own the fetch: the rows
/// arrive from the view's `@Query` through ``replaceSnapshots(_:calendar:)``, so
/// there is exactly one source of truth for "what is in the store" and it is the
/// one SwiftData keeps up to date by itself. A second, view-model-owned fetch
/// would have to be re-run by hand after every create, edit and delete — and the
/// day one of those call sites is forgotten, the ledger silently shows stale
/// data, which is the worst failure a ledger has.
///
/// Reference data (the accounts and categories the filter sheet offers) *is*
/// loaded here, through the repositories, because it is read once when the screen
/// appears rather than continuously observed.
///
/// ## Why filtering and grouping are computed, not cached
/// ``sections`` runs `TransactionFilter` and then `TransactionGrouper` on every
/// read. Both are pure functions over value types, the input is a person's
/// transaction list rather than a data set, and `@Observable` will only re-read
/// the property when one of the stored values it touches actually changes.
/// Caching would add an invalidation rule for every axis of the criteria — five
/// sets, two bounds, a range and a search string — and every one of those is a
/// chance to show a filter the user has already cleared.
@Observable
@MainActor
final class TransactionListViewModel {

    /// The live filter. Bound directly to the search field and the filter sheet,
    /// which is why it is `var` rather than `private(set)`: those two controls
    /// are the only writers, and both write through a `Binding`.
    var criteria = TransactionFilterCriteria()

    /// Text for an ``ErrorBanner``, or `nil` when there is nothing to report.
    ///
    /// Every failure on this screen lands here. Nothing is swallowed, and
    /// nothing on this screen is fatal: a delete that fails leaves the row in
    /// place, which is a state the user can see and retry from.
    private(set) var errorMessage: String?

    /// Unarchived accounts, for the filter sheet.
    private(set) var accounts: [AccountSnapshot] = []

    /// Unarchived categories, for the filter sheet.
    private(set) var categories: [CategorySnapshot] = []

    /// Every row currently in the store, newest first, as handed over by the
    /// view's `@Query`.
    private(set) var allSnapshots: [TransactionSnapshot] = []

    /// The calendar day boundaries are computed against.
    ///
    /// Seeded with the canonical UTC calendar so this type is constructible with
    /// no arguments (a `@State` property initializer cannot read the
    /// environment), and replaced with the user's real calendar the first time
    /// the view hands over its rows.
    private var calendar: Calendar = .baselineUTC

    private let filter = TransactionFilter()
    private let grouper = TransactionGrouper()

    init() {}

    // MARK: - Derived state

    /// The filtered rows, grouped into days, newest day first.
    var sections: [TransactionDaySection] {
        grouper.groupedByDay(filter.apply(criteria, to: allSnapshots), calendar: calendar)
    }

    /// `true` when the store has no transactions at all — a first-run state, not
    /// a filter result.
    var hasNoTransactions: Bool {
        allSnapshots.isEmpty
    }

    /// `true` when there are transactions but the current filter hides all of
    /// them. Distinguished from ``hasNoTransactions`` so the empty state can say
    /// which of the two happened; telling a user with 400 entries that they have
    /// none is how a filter gets mistaken for data loss.
    var hasNoMatches: Bool {
        !allSnapshots.isEmpty && sections.isEmpty
    }

    /// Whether any filter axis is constrained, for the toolbar button's state.
    var isFiltered: Bool {
        !criteria.isEmpty
    }

    /// The currency day totals are shown in: whichever the newest row uses.
    ///
    /// Phase 1 is single-currency — every account is created in one, and
    /// `TransactionService` copies the account's code onto each entry — so this
    /// is the currency of every row in practice. Reading it from the data rather
    /// than hardcoding `"USD"` means the day headers are already right for the
    /// first user whose accounts are not in dollars.
    var displayCurrencyCode: String {
        allSnapshots.first?.currencyCode ?? "USD"
    }

    // MARK: - Input

    /// Replaces the rows this screen is showing.
    ///
    /// Called from the view whenever its `@Query` result changes, with the
    /// calendar resolved from `AppEnvironment`. Cheap and idempotent: assigning
    /// an equal array changes nothing an observer can see.
    func replaceSnapshots(_ snapshots: [TransactionSnapshot], calendar: Calendar) {
        self.calendar = calendar
        self.allSnapshots = snapshots
    }

    /// Loads the accounts and categories the filter sheet offers.
    ///
    /// Unarchived only, because a filter listing an account the user has
    /// archived invites them to select something no new entry can use.
    func loadReferenceData(
        accounts accountRepository: any AccountRepository,
        categories categoryRepository: any CategoryRepository
    ) {
        do {
            accounts = try accountRepository.unarchived()
            categories = try categoryRepository.unarchived()
        } catch {
            report(error, fallback: "Couldn't load your accounts and categories for filtering.")
        }
    }

    /// Deletes one entry through the service.
    ///
    /// The row disappears because the ledger store updates after the write, not
    /// because anything here removes it from ``allSnapshots``. Optimistically
    /// dropping it locally would make a failed delete look like a success.
    func delete(_ id: UUID, using service: TransactionService) async {
        do {
            try await service.delete(id)
            errorMessage = nil
        } catch {
            report(error, fallback: "Couldn't delete that entry. Please try again.")
        }
    }

    /// Marks lines reconciled or not. The rows change when the ledger store
    /// updates after the write, as with ``delete(_:using:)``.
    func setReconciled(_ ids: [UUID], _ isReconciled: Bool, using service: TransactionService) async -> Bool {
        do {
            try await service.setReconciled(ids, isReconciled)
            errorMessage = nil
            return true
        } catch {
            report(error, fallback: "Couldn't change whether those lines are reconciled. Please try again.")
            return false
        }
    }

    /// Clears every filter axis, including the search text.
    func clearFilters() {
        criteria = TransactionFilterCriteria()
    }

    /// Dismisses the banner. The failure it described is not retried here — the
    /// user re-triggers whatever they were doing.
    func dismissError() {
        errorMessage = nil
    }

    // MARK: - Private

    /// `ServiceError` already carries copy written for a person, so it is
    /// preferred; anything else gets the caller's sentence rather than a raw
    /// `localizedDescription`, which is framework jargon and can contain a file
    /// path.
    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            errorMessage = serviceError.message
        } else {
            errorMessage = fallback
        }
    }
}
