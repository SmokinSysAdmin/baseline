import Foundation
import Observation

/// The insights screen's state: which window is on screen, and every figure derived
/// from it.
///
/// ## Why the range is computed rather than stored
/// One stored value moves: ``anchorDate``. The range on screen is always
/// `DateRangeFactory.range(for:containing:calendar:)` applied to it, so switching
/// scope re-derives the window *around the same instant* — a user looking at March
/// who taps "Year" gets 2025, not January. Storing both an anchor and a range would
/// mean two values that can disagree, and the one that disagrees silently is the one
/// every figure is computed from.
///
/// ## Why stepping moves the anchor and not the range
/// ``showPreviousPeriod()`` and ``showNextPeriod()`` ask the factory for the shifted
/// range and keep its *start* as the new anchor. That is the only formulation that is
/// correct across month lengths and daylight-saving transitions — the factory
/// re-derives the whole period from a calendar-unit shift rather than adding a fixed
/// number of seconds, which is the bug its own doc comment exists to prevent.
@Observable
@MainActor
final class InsightsViewModel {

    /// How many periods the trend chart shows, per scope.
    ///
    /// Different counts because the periods are different sizes: eight weeks is about
    /// two months of detail, six months is half a year, five years is as far back as
    /// a personal ledger is likely to reach. Each is small enough that every bar stays
    /// wide enough to read on a phone.
    private static let chartPeriodCounts: [DateRangeScope: Int] = [
        .week: 8,
        .month: 6,
        .year: 5
    ]

    /// Every transaction, handed over by the view's `@Query`. Each calculator narrows
    /// it to the window it needs, so there is nothing to pre-filter here.
    private(set) var transactions: [TransactionSnapshot] = []

    /// The instant the window on screen is derived from.
    private(set) var anchorDate: Date

    private var storedScopeIndex: Int
    private var calendar: Calendar

    private let factory = DateRangeFactory()
    private let cashflow = CashflowSummaryCalculator()
    private let breakdownCalculator = CategoryBreakdownCalculator()

    /// - Parameters:
    ///   - referenceDate: Where the screen opens. Defaulted so a view can build this
    ///     in a `@State` initializer, which cannot read the environment.
    ///   - scope: The window the screen opens on. A month, because a month is the
    ///     period a person's income and most of their bills actually arrive on.
    ///   - calendar: Replaced on every `replaceSnapshots` call by the environment's.
    init(referenceDate: Date = Date(), scope: DateRangeScope = .month, calendar: Calendar = .current) {
        self.anchorDate = referenceDate
        self.calendar = calendar
        self.storedScopeIndex = DateRangeScope.allCases.firstIndex(of: scope) ?? 0
    }

    // MARK: - Scope

    /// The titles ``ScopeSelector`` shows, in the order its index refers to.
    var scopeTitles: [String] { DateRangeScope.allCases.map(\.displayName) }

    /// The selected scope's index, bound straight to ``ScopeSelector``.
    ///
    /// A computed property with a clamping setter rather than a plain stored one: the
    /// selector is handed an `Int` binding, and an index outside the case list would
    /// otherwise reach ``scope`` and trap on a subscript. Clamping keeps a malformed
    /// value from crashing a screen over a segmented control.
    var scopeIndex: Int {
        get { storedScopeIndex }
        set { storedScopeIndex = min(max(newValue, 0), DateRangeScope.allCases.count - 1) }
    }

    /// The window's size.
    var scope: DateRangeScope { DateRangeScope.allCases[storedScopeIndex] }

    /// The window every figure on screen is computed over.
    var range: DateRange {
        factory.range(for: scope, containing: anchorDate, calendar: calendar)
    }

    func showPreviousPeriod() { step(by: -1) }

    func showNextPeriod() { step(by: 1) }

    private func step(by steps: Int) {
        anchorDate = factory.shifted(range, by: steps, scope: scope, calendar: calendar).start
    }

    // MARK: - Derived figures

    /// Income, expenses, net and savings rate for the window.
    ///
    /// `savingsRate` stays `Double?` all the way to the view on purpose: `nil` means
    /// "no income to compute a rate against", which is a different statement from a
    /// rate of zero, and collapsing the two here would make it impossible for the card
    /// to say so.
    var summary: CashflowSummary {
        cashflow.summary(transactions: transactions, in: range)
    }

    /// Spending by category for the window, already sorted descending by amount.
    var expenseBreakdown: CategoryBreakdown {
        breakdownCalculator.breakdown(transactions: transactions, kind: .expense, in: range)
    }

    /// The trend chart's periods: the window on screen plus the ones before it, one
    /// bucket per period with no gaps.
    ///
    /// `CashflowSummaryCalculator.buckets` fills every period in the span, including
    /// ones with no transactions at all, which is exactly what a trend needs: a quiet
    /// month is a fact about the money, and a chart that skipped it would imply the
    /// periods either side were adjacent.
    var chartBuckets: [CashflowBucket] {
        let count = Self.chartPeriodCounts[scope] ?? 6
        let current = range
        let firstStart = factory.shifted(current, by: -(count - 1), scope: scope, calendar: calendar).start
        let span = DateRange(start: firstStart, end: current.end)
        return cashflow.buckets(transactions: transactions, in: span, scope: scope, calendar: calendar)
    }

    /// `true` when nothing at all was recorded in the window — no income and no
    /// spending — so the screen can explain that instead of drawing empty cards.
    var hasNoActivity: Bool {
        summary.income.isZero && summary.expenses.isZero
    }

    /// The currency figures are printed in, read from the ledger because Phase 1 does
    /// no currency conversion; see `AccountBalanceCalculator.combinedTotals(for:transactions:)`.
    var displayCurrencyCode: String {
        transactions.first?.currencyCode ?? "USD"
    }

    /// A label for the window on screen: `"3 – 9 Mar 2025"`, `"March 2025"`, `"2025"`.
    ///
    /// The week form ends on the range's **last included day**, one day back from the
    /// exclusive `end`. Printing `end` itself would name a day that is not in the
    /// window — the off-by-one that half-open ranges are designed to avoid and that
    /// display code is the easiest place to reintroduce.
    ///
    /// The boundary arithmetic uses the injected calendar; the *rendering* uses the
    /// device's locale and time zone, which is what a person reading a date expects.
    /// The two agree in the app, where `AppEnvironment.calendar` is `Calendar.current`
    /// with at most a week-start override applied.
    var rangeTitle: String {
        switch scope {
        case .week:
            let lastDay = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
            let first = range.start.formatted(.dateTime.day().month(.abbreviated))
            let last = lastDay.formatted(.dateTime.day().month(.abbreviated).year())
            return "\(first) – \(last)"
        case .month:
            return range.start.formatted(.dateTime.month(.wide).year())
        case .year:
            return range.start.formatted(.dateTime.year())
        }
    }

    // MARK: - Input

    /// Replaces the ledger and the calendar the window is derived in. Cheap and
    /// idempotent, so it is safe to call on every body pass.
    func replaceSnapshots(_ transactions: [TransactionSnapshot], calendar: Calendar) {
        self.transactions = transactions
        self.calendar = calendar
    }
}
