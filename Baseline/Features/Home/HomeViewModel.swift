import Foundation
import Observation

/// Everything the home screen is derived from, in one comparable value.
///
/// ## Why one struct instead of four parameters
/// The screen watches four `@Query`s, and `onChange(of:)` needs a single `Equatable`
/// value to compare. Bundling them means one comparison and one hand-over per body pass
/// rather than four modifiers that each have to re-send the other three — the shape
/// `AccountListView` already has to live with for two.
struct HomeSnapshots: Equatable {

    var accounts: [AccountSnapshot] = []
    var categories: [CategorySnapshot] = []
    var transactions: [TransactionSnapshot] = []
    var rules: [RecurringRuleSnapshot] = []

    /// The first-run state, and what the view model holds before its first hand-over.
    static let empty = HomeSnapshots()
}

/// The home screen's state: net worth per currency, this month's shape, what is coming
/// up, and what was recorded most recently.
///
/// ## What it owns and what it does not
/// Derivation, not fetching. Every list arrives from the view's `@Query`s through
/// ``replace(_:now:calendar:)``, so an entry added, a rule posted or an account archived
/// reaches this screen because SwiftData re-ran the query — never because something here
/// remembered to reload. Same argument as `AccountListViewModel` and `InsightsViewModel`.
///
/// ## Money is never summed across currencies
/// ``currencyTotals`` is built from
/// `AccountBalanceCalculator.combinedTotals(for:transactions:)`, which is keyed by ISO
/// 4217 code because Phase 1 has no exchange rate to fold a EUR balance into a USD one.
/// The home screen therefore shows one line per currency and never a single combined
/// figure — the identical rule, and the identical `CurrencyTotal` value, that the
/// accounts screen uses. A grand total here would be the one number on the screen that
/// is not any amount of money the user actually has.
@Observable
@MainActor
final class HomeViewModel {

    /// How many accounts the stripe shows before it stops. Four fits a phone's width in
    /// two scrolls and keeps the card from becoming the whole screen.
    static let accountStripeLimit = 4

    /// How many upcoming items the preview strip shows. Three is enough to answer "what
    /// is about to land"; the full list is one tap away.
    static let upcomingLimit = 3

    /// How many recent entries the activity list shows.
    static let recentActivityLimit = 5

    /// The lists everything below is derived from.
    private(set) var snapshots: HomeSnapshots = .empty

    /// The instant "this month" and "due soon" are measured against.
    ///
    /// Refreshed on every hand-over **and on every return to the foreground**, rather than
    /// captured at init. The second half is what makes a screen left open overnight roll
    /// into the new month: hand-overs only happen when the queries change, and a ledger
    /// nobody touched produces none, so without the foreground refresh this would still
    /// hold yesterday's instant.
    private(set) var now: Date

    private var calendar: Calendar

    private let balances = AccountBalanceCalculator()
    private let cashflow = CashflowSummaryCalculator()
    private let ranges = DateRangeFactory()
    private let scheduler = RecurrenceScheduler()

    /// - Parameters:
    ///   - referenceDate: Where the screen opens. Defaulted so a view can build this in a
    ///     `@State` initializer, which cannot read the environment.
    ///   - calendar: Replaced on every ``replace(_:now:calendar:)`` call by the
    ///     environment's, which carries the user's week-start override.
    init(referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.now = referenceDate
        self.calendar = calendar
    }

    // MARK: - Input

    /// Replaces the lists, the instant they are measured against, and the calendar.
    ///
    /// Cheap and idempotent: assigning an equal value changes nothing an observer can
    /// see, so this is safe to call on every hand-over and on every return to the
    /// foreground — which is exactly when `HomeView` calls it. It is **not** called from
    /// `body`: `now` is a fresh `Date()` every time, so a body-pass call would both trip
    /// "Modifying state during view update" and never settle.
    func replace(_ snapshots: HomeSnapshots, now: Date, calendar: Calendar) {
        self.snapshots = snapshots
        self.now = now
        self.calendar = calendar
    }

    // MARK: - First run

    /// `true` when there is nothing at all to summarise — no accounts, no entries, no
    /// rules. Only then does the screen show an empty state instead of cards.
    var hasNothingYet: Bool {
        snapshots.accounts.isEmpty && snapshots.transactions.isEmpty && snapshots.rules.isEmpty
    }

    // MARK: - Net worth

    /// One total per currency, in code order.
    ///
    /// Archived accounts are **included**, per `AccountRepository`'s rule: an archived
    /// account's balance is still real money, and a net figure that quietly dropped it
    /// would be wrong.
    ///
    /// Entries with no account are **not** here — `combinedTotals` is built account by
    /// account and cannot reach them. They are not dropped either: see
    /// ``unassignedTotals``, which the card renders on its own lines.
    var currencyTotals: [CurrencyTotal] {
        balances.combinedTotals(for: snapshots.accounts, transactions: snapshots.transactions)
            .map { CurrencyTotal(currencyCode: $0.key, total: $0.value) }
            .sorted { $0.currencyCode < $1.currencyCode }
    }

    /// `true` once more than one currency is in play, which is what makes the screen
    /// label its totals per currency and say that nothing is converted.
    var hasMixedCurrencies: Bool { currencyTotals.count > 1 }

    /// Money that belongs to no account, one line per currency, in code order.
    ///
    /// ## Why this exists at all
    /// ``currencyTotals`` comes from `AccountBalanceCalculator.combinedTotals`, which is
    /// built account by account and therefore cannot see a transaction whose `accountID`
    /// is `nil`. That calculator states the obligation it is handing over: excluded
    /// entries are "the UI's job to surface … separately … so that money is never dropped
    /// from a report without the user being told where it went". This is that surface,
    /// and "Net worth" is the strongest claim in the app to be making without it.
    ///
    /// Unassigned money is not a corner case. `AccountService`'s hard-delete path leaves
    /// entries with a `nil` account, `RecurringPostingService` posts occurrences with no
    /// account on purpose, and `RecurringEditorView` tells the user in so many words that
    /// filing something as unassigned is fine. `CashflowSummaryCalculator` filters on date
    /// alone, so every one of those entries is already inside ``monthSummary`` — without
    /// this, the two cards on this one screen would be counting different money.
    ///
    /// ## Kept beside the totals, never folded into them
    /// These are returned as their own lines rather than added to ``currencyTotals``,
    /// grouped by the **transaction's** own `currencyCode` because there is no account to
    /// read a currency from. A currency whose unassigned entries happen to net to zero is
    /// dropped: there is nothing to disclose, and a row of zeroes is noise on the one card
    /// that has to be read at a glance.
    var unassignedTotals: [CurrencyTotal] {
        var byCode: [String: Money] = [:]
        for transaction in snapshots.transactions where transaction.accountID == nil {
            let existing = byCode[transaction.currencyCode] ?? .zero
            byCode[transaction.currencyCode] = existing + transaction.signedAmount
        }
        return byCode
            .filter { !$0.value.isZero }
            .map { CurrencyTotal(currencyCode: $0.key, total: $0.value) }
            .sorted { $0.currencyCode < $1.currencyCode }
    }

    /// `true` when there is unassigned money to disclose, which is what adds the extra
    /// sentence to the net-worth card's note.
    var hasUnassignedMoney: Bool { !unassignedTotals.isEmpty }

    /// Every account's balance, keyed by id. Computed once per read and shared by the
    /// stripe's rows.
    var accountBalances: [UUID: Money] {
        balances.balances(for: snapshots.accounts, transactions: snapshots.transactions)
    }

    /// One account's balance, or zero for an id this screen has not seen — the row is
    /// about to leave the list on the next query pass anyway, and a blank column in the
    /// meantime reads as a failure to load.
    func balance(for id: UUID) -> Money {
        accountBalances[id] ?? .zero
    }

    /// The accounts worth putting on the stripe: the ones in daily use, in the user's own
    /// order, capped at ``accountStripeLimit``.
    var stripeAccounts: [AccountSnapshot] {
        snapshots.accounts
            .filter { !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
            .prefix(Self.accountStripeLimit)
            .map { $0 }
    }

    /// How many open accounts the stripe could not fit, so the card can say so rather
    /// than silently truncating.
    var hiddenAccountCount: Int {
        max(snapshots.accounts.filter { !$0.isArchived }.count - Self.accountStripeLimit, 0)
    }

    // MARK: - This month

    /// The calendar month containing ``now``, in the injected calendar.
    var monthRange: DateRange {
        ranges.range(for: .month, containing: now, calendar: calendar)
    }

    /// `"March 2025"`. Boundaries come from the injected calendar; the rendering uses the
    /// device's locale, which is what a person reading a month expects.
    var monthTitle: String {
        monthRange.start.formatted(.dateTime.month(.wide).year())
    }

    /// Money in, money out, the net of the two and the share of income kept.
    ///
    /// `savingsRate` stays `Double?` all the way to the card: `nil` means "no income to
    /// compute a rate against", which is a different statement from a rate of zero.
    var monthSummary: CashflowSummary {
        cashflow.summary(transactions: snapshots.transactions, in: monthRange)
    }

    /// The currency this month's figures are printed in.
    ///
    /// The ledger's own leading currency, matching `InsightsViewModel`: the cashflow
    /// calculator folds every entry in the window regardless of denomination, so in a
    /// mixed-currency ledger this figure is a sum of unlike units. That is why
    /// ``hasMixedCurrencies`` exists — the screen says so out loud instead of implying a
    /// conversion happened.
    var displayCurrencyCode: String {
        snapshots.transactions.first?.currencyCode ?? snapshots.accounts.first?.currencyCode ?? "USD"
    }

    // MARK: - Upcoming

    /// The next few recurring items owed a posting, soonest first.
    ///
    /// Rules with no due date at all — paused, or run past their end date — are left out:
    /// nothing is owed for them, so they are not "upcoming" in any sense a home screen
    /// should imply. Due dates are recomputed by `RecurrenceScheduler` rather than read
    /// from the record's cached column, which is documented as non-authoritative.
    var upcoming: [RecurringEntry] {
        snapshots.rules
            .filter { $0.isActive }
            .compactMap { rule -> RecurringEntry? in
                guard let due = scheduler.nextDueDate(rule: rule, calendar: calendar) else {
                    return nil
                }
                return entry(for: rule, nextDueDate: due)
            }
            .sorted { lhs, rhs in
                let left = lhs.nextDueDate ?? .distantFuture
                let right = rhs.nextDueDate ?? .distantFuture
                if left != right { return left < right }
                return lhs.rule.name < rhs.rule.name
            }
            .prefix(Self.upcomingLimit)
            .map { $0 }
    }

    var hasUpcoming: Bool { !upcoming.isEmpty }

    /// Resolves one rule's labels.
    ///
    /// `RecurringRuleSnapshot` carries only ids for its account and category, so the
    /// names and the currency are looked up here — once per row, from lists already in
    /// memory — exactly as `RecurringListViewModel` does it. Both lookups fall back to a
    /// readable word rather than an empty label.
    private func entry(for rule: RecurringRuleSnapshot, nextDueDate: Date) -> RecurringEntry {
        let category = snapshots.categories.first { $0.id == rule.categoryID }
        let account = snapshots.accounts.first { $0.id == rule.accountID }
        return RecurringEntry(
            rule: rule,
            nextDueDate: nextDueDate,
            categoryName: category?.name ?? "Uncategorized",
            symbolName: category?.symbolName ?? "",
            colorHex: category?.colorHex ?? "",
            accountName: account?.name ?? "Unassigned",
            currencyCode: account?.currencyCode ?? displayCurrencyCode
        )
    }

    // MARK: - Recent activity

    /// The most recently dated entries, newest first.
    ///
    /// Sorted here rather than trusting the query's order, so this stays correct if the
    /// screen's `@Query` is ever re-sorted for another reason.
    var recentActivity: [TransactionSnapshot] {
        snapshots.transactions
            .sorted { $0.date > $1.date }
            .prefix(Self.recentActivityLimit)
            .map { $0 }
    }

    var hasRecentActivity: Bool { !recentActivity.isEmpty }
}
