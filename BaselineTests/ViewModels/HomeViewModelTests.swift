import XCTest
@testable import Baseline

/// Behavioural tests for ``HomeViewModel``.
///
/// No persistence stack and no services: this type takes four snapshot arrays through
/// ``HomeViewModel/replace(_:now:calendar:)`` and derives everything else, so every
/// scenario below is a hand-built ``HomeSnapshots`` plus a pinned `Calendar`.
///
/// Every expected figure is derived by hand in minor units — `$100.00` is `10_000`, and
/// the arithmetic that produces a total is written out in a comment — so a failure names
/// a wrong number instead of sending the reader back to the implementation to find out
/// what the code would have said.
///
/// ## Why nothing here asserts a formatted month name
/// ``HomeViewModel/monthTitle`` renders `monthRange.start` with
/// `.formatted(.dateTime.month(.wide).year())`, which resolves against the *process's*
/// locale and time zone rather than against the injected calendar. That is correct in
/// production, where the injected calendar is `Calendar.current` and the two agree, but
/// it means a test pinning a UTC calendar on a runner set to a western time zone would
/// see the first instant of March rendered as "February". So the title assertions below
/// pin the behaviour that is actually calendar-independent: the year, and the fact that
/// the title moves with the month and only with the month.
@MainActor
final class HomeViewModelTests: XCTestCase {

    // MARK: - Fixture identifiers

    private let everydayID = UUID()
    private let savingsID = UUID()
    private let euroID = UUID()
    private let archivedID = UUID()
    private let groceriesID = UUID()

    /// UTC, so no assertion depends on the runner's time zone or on a DST transition.
    private let calendar = TestCalendar.utc

    /// Mid-March, mid-day: far from both month boundaries, so only the tests that
    /// deliberately sit on one are affected by one.
    private let now = TestCalendar.date(2025, 3, 15, hour: 12)

    // MARK: - First run

    func testAnEntirelyEmptyStoreIsTheFirstRunState() {
        let viewModel = makeViewModel(now: now)

        XCTAssertTrue(viewModel.hasNothingYet)
        XCTAssertEqual(viewModel.snapshots, .empty)
        // The screen's first-run branch and the value the view model holds before its
        // first hand-over have to be the same thing, or the `initial: true` hand-over
        // would flash a populated screen on top of an empty one.
        XCTAssertEqual(HomeSnapshots.empty, HomeSnapshots())
    }

    func testAnyOneOfTheThreeListsIsEnoughToLeaveTheFirstRunState() {
        // Three separate assertions on purpose: `hasNothingYet` is an `&&` of three
        // emptiness checks, and a single combined fixture would pass even if two of the
        // three terms were dropped.
        let withAccounts = makeViewModel(now: now, accounts: [usdAccount(id: everydayID)])
        XCTAssertFalse(withAccounts.hasNothingYet)

        let withTransactions = makeViewModel(now: now, transactions: [income(10_000, day: 4)])
        XCTAssertFalse(withTransactions.hasNothingYet)

        let withRules = makeViewModel(now: now, rules: [rule(named: "Rent", day: 20)])
        XCTAssertFalse(withRules.hasNothingYet)
    }

    // MARK: - Net worth

    func testCurrencyTotalsAreOnePerCodeInAscendingCodeOrder() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [
                // Declared USD-first so ascending code order has to reorder them.
                usdAccount(id: everydayID, opening: 10_000),
                usdAccount(id: savingsID, opening: 4_000),
                SnapshotFixtures.makeAccount(
                    id: euroID,
                    name: "Euro pot",
                    openingBalance: Money(minorUnits: 5_000),
                    currencyCode: "EUR"
                )
            ],
            transactions: [
                expense(2_500, accountID: everydayID, day: 4),
                income(1_000, accountID: everydayID, day: 6)
            ]
        )

        XCTAssertEqual(viewModel.currencyTotals.map(\.currencyCode), ["EUR", "USD"])
        XCTAssertEqual(viewModel.currencyTotals.first?.total, Money(minorUnits: 5_000))
        // USD: 10_000 opening - 2_500 spent + 1_000 earned, plus savings' 4_000 opening.
        XCTAssertEqual(viewModel.currencyTotals.last?.total, Money(minorUnits: 12_500))
    }

    func testAnArchivedAccountStillCountsTowardsNetWorth() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [
                usdAccount(id: everydayID, opening: 10_000),
                SnapshotFixtures.makeAccount(
                    id: archivedID,
                    name: "Old card",
                    openingBalance: Money(minorUnits: 3_300),
                    isArchived: true
                )
            ]
        )

        // The documented rule, and the easiest one on this screen to break: an archived
        // account's balance is still real money. 10_000 + 3_300.
        XCTAssertEqual(viewModel.currencyTotals.map(\.currencyCode), ["USD"])
        XCTAssertEqual(viewModel.currencyTotals.first?.total, Money(minorUnits: 13_300))
    }

    func testMixedCurrenciesIsTrueOnlyOnceASecondCodeIsInPlay() {
        let single = makeViewModel(now: now, accounts: [usdAccount(id: everydayID)])
        XCTAssertFalse(single.hasMixedCurrencies)

        let mixed = makeViewModel(
            now: now,
            accounts: [
                usdAccount(id: everydayID),
                SnapshotFixtures.makeAccount(id: euroID, name: "Euro pot", currencyCode: "EUR")
            ]
        )
        XCTAssertTrue(mixed.hasMixedCurrencies)

        // No accounts at all is not "mixed": there is nothing to convert between.
        XCTAssertFalse(makeViewModel(now: now).hasMixedCurrencies)
    }

    func testBalancesAreKeyedByIdAndCoverArchivedAccounts() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [
                usdAccount(id: everydayID, opening: 10_000),
                SnapshotFixtures.makeAccount(
                    id: archivedID,
                    name: "Old card",
                    openingBalance: Money(minorUnits: 3_300),
                    isArchived: true
                )
            ],
            transactions: [expense(2_500, accountID: everydayID, day: 4)]
        )

        XCTAssertEqual(viewModel.accountBalances.count, 2)
        XCTAssertEqual(viewModel.accountBalances[everydayID], Money(minorUnits: 7_500))
        XCTAssertEqual(viewModel.accountBalances[archivedID], Money(minorUnits: 3_300))
        XCTAssertEqual(viewModel.balance(for: everydayID), Money(minorUnits: 7_500))

        // An id this screen has not seen reads as zero rather than as a missing figure:
        // the row is about to leave the list on the next query pass anyway, and a blank
        // column in the meantime reads as a failure to load.
        XCTAssertEqual(viewModel.balance(for: UUID()), .zero)
    }

    // MARK: - Unassigned money

    func testMoneyWithNoAccountSurfacesOnItsOwnLine() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [usdAccount(id: everydayID, opening: 10_000)],
            transactions: [
                expense(2_500, accountID: everydayID, day: 4),
                // No account: a rule posted without one, or the leftovers of a
                // hard-deleted account. `AccountBalanceCalculator` cannot see either.
                expense(1_200, day: 6),
                income(500, day: 9)
            ]
        )

        // The per-account side is untouched: 10_000 opening - 2_500 spent.
        XCTAssertEqual(viewModel.currencyTotals.map(\.currencyCode), ["USD"])
        XCTAssertEqual(viewModel.currencyTotals.first?.total, Money(minorUnits: 7_500))

        // And the money with nowhere to go is stated rather than dropped: 500 in,
        // 1_200 out.
        XCTAssertTrue(viewModel.hasUnassignedMoney)
        XCTAssertEqual(
            viewModel.unassignedTotals,
            [CurrencyTotal(currencyCode: "USD", total: Money(minorUnits: -700))]
        )
    }

    func testAnUnassignedEntryNeverLeaksIntoTheAccountTotals() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [usdAccount(id: everydayID, opening: 0)],
            transactions: [
                income(9_900, day: 5),
                // A currency no account uses at all. If this ever reached
                // `currencyTotals` it would invent a EUR *account* balance out of one
                // loose entry, which is not a figure the user has anywhere.
                SnapshotFixtures.makeTransaction(
                    amount: Money(minorUnits: 4_000),
                    kind: .expense,
                    date: TestCalendar.date(2025, 3, 7),
                    currencyCode: "EUR"
                )
            ]
        )

        XCTAssertEqual(viewModel.currencyTotals.map(\.currencyCode), ["USD"])
        XCTAssertEqual(viewModel.currencyTotals.first?.total, .zero)
        // One account currency only, so the card keeps its single headline figure even
        // though a second currency is on screen below it.
        XCTAssertFalse(viewModel.hasMixedCurrencies)

        XCTAssertEqual(viewModel.unassignedTotals.map(\.currencyCode), ["EUR", "USD"])
    }

    func testUnassignedMoneyInTwoCurrenciesStaysOnSeparateLines() {
        let viewModel = makeViewModel(
            now: now,
            transactions: [
                expense(1_000, day: 3),
                SnapshotFixtures.makeTransaction(
                    amount: Money(minorUnits: 2_500),
                    kind: .income,
                    date: TestCalendar.date(2025, 3, 5),
                    currencyCode: "EUR"
                ),
                SnapshotFixtures.makeTransaction(
                    amount: Money(minorUnits: 500),
                    kind: .expense,
                    date: TestCalendar.date(2025, 3, 6),
                    currencyCode: "EUR"
                )
            ]
        )

        // The cardinal rule, restated on the one derivation that had to build its own
        // grouping: EUR 2_500 - 500 and USD -1_000 are two facts, and -1_000 + 2_000 is
        // not a third. Ascending code order, same as `currencyTotals`.
        XCTAssertEqual(
            viewModel.unassignedTotals,
            [
                CurrencyTotal(currencyCode: "EUR", total: Money(minorUnits: 2_000)),
                CurrencyTotal(currencyCode: "USD", total: Money(minorUnits: -1_000))
            ]
        )
    }

    func testNothingUnassignedIsDisclosedWhenThereIsNoneOrItNetsToZero() {
        let assignedOnly = makeViewModel(
            now: now,
            accounts: [usdAccount(id: everydayID, opening: 10_000)],
            transactions: [expense(2_500, accountID: everydayID, day: 4)]
        )
        XCTAssertFalse(assignedOnly.hasUnassignedMoney)
        XCTAssertTrue(assignedOnly.unassignedTotals.isEmpty)

        // The ordinary app has nothing unassigned at all, and an empty dashboard must not
        // grow a line about it.
        XCTAssertTrue(makeViewModel(now: now).unassignedTotals.isEmpty)

        // 3_000 in and 3_000 out with no account leaves nothing to disclose. A row
        // reading zero on the one card that has to be read at a glance is an invitation
        // to worry about a problem the user does not have.
        let cancellingOut = makeViewModel(
            now: now,
            transactions: [income(3_000, day: 2), expense(3_000, day: 8)]
        )
        XCTAssertFalse(cancellingOut.hasUnassignedMoney)
        XCTAssertTrue(cancellingOut.unassignedTotals.isEmpty)
    }

    // MARK: - The account stripe

    func testTheStripeShowsOpenAccountsInSortIndexOrder() {
        let viewModel = makeViewModel(
            now: now,
            accounts: [
                // Declared out of order, and with an archived account in the middle, so
                // neither the ordering nor the filter can pass by accident.
                SnapshotFixtures.makeAccount(name: "Third", sortIndex: 2),
                SnapshotFixtures.makeAccount(name: "Hidden", sortIndex: 1, isArchived: true),
                SnapshotFixtures.makeAccount(name: "First", sortIndex: 0)
            ]
        )

        XCTAssertEqual(viewModel.stripeAccounts.map(\.name), ["First", "Third"])
        XCTAssertEqual(viewModel.hiddenAccountCount, 0)
    }

    func testTheStripeStopsAtItsLimitAndSaysHowManyItLeftOut() {
        let overflow = makeViewModel(now: now, accounts: openAccounts(HomeViewModel.accountStripeLimit + 3))

        // Asserted against the constant rather than a literal: the point of the test is
        // that the cap is honoured, not what this month's cap happens to be.
        assertStripeShowsFirst(HomeViewModel.accountStripeLimit, on: overflow)
        XCTAssertEqual(overflow.hiddenAccountCount, 3)

        let atCap = makeViewModel(now: now, accounts: openAccounts(HomeViewModel.accountStripeLimit))
        XCTAssertEqual(atCap.stripeAccounts.count, HomeViewModel.accountStripeLimit)
        XCTAssertEqual(atCap.hiddenAccountCount, 0)

        let belowCap = makeViewModel(now: now, accounts: openAccounts(HomeViewModel.accountStripeLimit - 1))
        XCTAssertEqual(belowCap.hiddenAccountCount, 0)

        // Archived accounts are not "more accounts the stripe could not fit" — they are
        // accounts the user asked not to see, so they never inflate the affordance.
        let withArchived = makeViewModel(
            now: now,
            accounts: openAccounts(HomeViewModel.accountStripeLimit) + [
                SnapshotFixtures.makeAccount(name: "Hidden one", sortIndex: 90, isArchived: true),
                SnapshotFixtures.makeAccount(name: "Hidden two", sortIndex: 91, isArchived: true)
            ]
        )
        XCTAssertEqual(withArchived.hiddenAccountCount, 0)
    }

    // MARK: - This month

    func testTheMonthIsTheCalendarMonthContainingNowInTheInjectedCalendar() {
        let viewModel = makeViewModel(now: now)

        XCTAssertEqual(viewModel.monthRange.start, TestCalendar.date(2025, 3, 1))
        XCTAssertEqual(viewModel.monthRange.end, TestCalendar.date(2025, 4, 1))
        XCTAssertTrue(viewModel.monthTitle.contains("2025"))
    }

    func testTheMonthBoundaryIsHalfOpen() throws {
        let viewModel = makeViewModel(now: now, transactions: boundaryTransactions)

        // In: the first instant of March (10_000 in) and the last second of it (2_500
        // out). Out: one second before March, and the first instant of April — the
        // instant that a closed range would double-count into both months.
        XCTAssertEqual(viewModel.monthSummary.income, Money(minorUnits: 10_000))
        XCTAssertEqual(viewModel.monthSummary.expenses, Money(minorUnits: 2_500))
        XCTAssertEqual(viewModel.monthSummary.net, Money(minorUnits: 7_500))
        // 7_500 / 10_000.
        XCTAssertEqual(try XCTUnwrap(viewModel.monthSummary.savingsRate), 0.75, accuracy: 0.000_001)
    }

    func testSavingsRateIsNilWithoutIncomeRatherThanZero() throws {
        let spendingOnly = makeViewModel(now: now, transactions: [expense(3_200, day: 9)])

        // `nil` and `0` are different financial statements — "there was no income to
        // work a share out of" versus "income arrived and none of it was kept" — and the
        // card renders them differently, so this must never collapse to zero.
        XCTAssertNil(spendingOnly.monthSummary.savingsRate)
        XCTAssertEqual(spendingOnly.monthSummary.net, Money(minorUnits: -3_200))

        let earning = makeViewModel(
            now: now,
            transactions: [income(20_000, day: 3), expense(5_000, day: 9)]
        )
        // (20_000 - 5_000) / 20_000.
        XCTAssertEqual(try XCTUnwrap(earning.monthSummary.savingsRate), 0.75, accuracy: 0.000_001)
    }

    func testHandingOverALaterInstantRollsEveryMonthFigure() {
        let viewModel = makeViewModel(now: now, transactions: boundaryTransactions)
        let marchTitle = viewModel.monthTitle

        XCTAssertEqual(viewModel.monthRange.start, TestCalendar.date(2025, 3, 1))
        XCTAssertEqual(viewModel.monthSummary.income, Money(minorUnits: 10_000))

        // Same lists, a later instant. This is precisely what `HomeView`'s scene-phase
        // modifier does when a dashboard left open overnight comes back to the
        // foreground: the `@Query` results have not changed, so no ordinary hand-over
        // fires, and re-reading `Date()` is the only thing that moves the month on.
        let april = TestCalendar.date(2025, 4, 10, hour: 9)
        viewModel.replace(HomeSnapshots(transactions: boundaryTransactions), now: april, calendar: calendar)

        XCTAssertEqual(viewModel.now, april)
        XCTAssertEqual(viewModel.monthRange.start, TestCalendar.date(2025, 4, 1))
        XCTAssertNotEqual(viewModel.monthTitle, marchTitle)
        // The entry on April's first instant — excluded from March above — is April's.
        XCTAssertEqual(viewModel.monthSummary.income, Money(minorUnits: 700))
        XCTAssertEqual(viewModel.monthSummary.expenses, .zero)
    }

    func testTheInjectedCalendarDecidesTheMonthBoundaryNotCalendarCurrent() {
        // The first instant of April in UTC is still 31 March in US Central, so the two
        // calendars disagree about which month contains this exact instant. If anything
        // in the view model reached for `Calendar.current`, one of these two would be
        // wrong on most runners and both would be wrong on some.
        let firstInstantOfApril = TestCalendar.date(2025, 4, 1)

        let utc = makeViewModel(now: firstInstantOfApril)
        XCTAssertEqual(utc.monthRange.start, TestCalendar.date(2025, 4, 1))

        let chicago = makeViewModel(now: firstInstantOfApril, calendar: TestCalendar.chicago)
        XCTAssertEqual(
            chicago.monthRange.start,
            TestCalendar.date(2025, 3, 1, calendar: TestCalendar.chicago)
        )
        XCTAssertNotEqual(chicago.monthRange.start, utc.monthRange.start)
    }

    func testDisplayCurrencyPrefersTheLedgerThenTheAccountsThenUSD() {
        let fromLedger = makeViewModel(
            now: now,
            accounts: [SnapshotFixtures.makeAccount(id: euroID, name: "Euro pot", currencyCode: "EUR")],
            transactions: [
                SnapshotFixtures.makeTransaction(date: TestCalendar.date(2025, 3, 4), currencyCode: "GBP")
            ]
        )
        XCTAssertEqual(fromLedger.displayCurrencyCode, "GBP")

        let fromAccounts = makeViewModel(
            now: now,
            accounts: [SnapshotFixtures.makeAccount(id: euroID, name: "Euro pot", currencyCode: "EUR")]
        )
        XCTAssertEqual(fromAccounts.displayCurrencyCode, "EUR")

        XCTAssertEqual(makeViewModel(now: now).displayCurrencyCode, "USD")
    }

    // MARK: - Coming up

    func testOnlyRulesThatAreActuallyOwedSomethingAreUpcoming() {
        let ended = SnapshotFixtures.makeRecurringRule(
            name: "Finished",
            anchorDate: TestCalendar.date(2025, 3, 20),
            // The next occurrence falls after the rule's end date, so the scheduler has
            // no due date for it at all — nothing is owed, so it is not "upcoming".
            endDate: TestCalendar.date(2025, 3, 5)
        )
        let viewModel = makeViewModel(
            now: now,
            rules: [
                rule(named: "Paused", day: 18, isActive: false),
                ended,
                rule(named: "Live", day: 22)
            ]
        )

        XCTAssertEqual(viewModel.upcoming.map(\.rule.name), ["Live"])
        XCTAssertTrue(viewModel.hasUpcoming)
        XCTAssertFalse(makeViewModel(now: now).hasUpcoming)
    }

    func testUpcomingIsSoonestFirstWithTiesBrokenByName() {
        let viewModel = makeViewModel(
            now: now,
            rules: [
                // Declared reverse-alphabetically and out of date order, so neither the
                // sort nor the tiebreak can pass on input order alone.
                rule(named: "Zebra gym", day: 20),
                rule(named: "Netflix", day: 18),
                rule(named: "Apple music", day: 20)
            ]
        )

        XCTAssertEqual(
            viewModel.upcoming.map(\.rule.name),
            ["Netflix", "Apple music", "Zebra gym"]
        )
    }

    func testAnOverdueRuleIsKeptAndSortsAheadOfEverything() throws {
        let viewModel = makeViewModel(
            now: now,
            rules: [rule(named: "Netflix", day: 18), rule(named: "Rent", day: 1)]
        )

        // A bill that is already late is the most urgent thing a home screen can say, so
        // it is never filtered out for being in the past.
        XCTAssertEqual(viewModel.upcoming.map(\.rule.name), ["Rent", "Netflix"])
        let rent = try XCTUnwrap(viewModel.upcoming.first)
        XCTAssertEqual(rent.nextDueDate, TestCalendar.date(2025, 3, 1))
        XCTAssertLessThan(try XCTUnwrap(rent.nextDueDate), viewModel.now)
    }

    func testUpcomingStopsAtItsLimit() {
        let viewModel = makeViewModel(
            now: now,
            rules: [
                rule(named: "Rent", day: 1),
                rule(named: "Netflix", day: 18),
                rule(named: "Apple music", day: 20),
                rule(named: "Zebra gym", day: 20),
                rule(named: "Water", day: 25)
            ]
        )

        XCTAssertEqual(viewModel.upcoming.count, HomeViewModel.upcomingLimit)
        // The *earliest* ones survive the cap, not whichever happened to be handed over
        // first — the cap is applied after the sort.
        XCTAssertEqual(viewModel.upcoming.first?.rule.name, "Rent")
    }

    func testUpcomingLabelsAreResolvedFromTheCategoryAndAccountLists() throws {
        let viewModel = makeViewModel(
            now: now,
            accounts: [
                SnapshotFixtures.makeAccount(id: everydayID, name: "Everyday", currencyCode: "EUR")
            ],
            categories: [
                SnapshotFixtures.makeCategory(
                    id: groceriesID,
                    name: "Groceries",
                    symbolName: "cart.fill",
                    colorHex: "#166E74"
                )
            ],
            // "GBP" so the fallback currency below is demonstrably the ledger's leading
            // code and not the one account's.
            transactions: [
                SnapshotFixtures.makeTransaction(date: TestCalendar.date(2025, 3, 2), currencyCode: "GBP")
            ],
            rules: [
                rule(named: "A resolved", day: 16, accountID: everydayID, categoryID: groceriesID),
                rule(named: "B unlinked", day: 17),
                rule(named: "C dangling", day: 18, categoryID: UUID())
            ]
        )

        let resolved = try XCTUnwrap(viewModel.upcoming.first { $0.rule.name == "A resolved" })
        XCTAssertEqual(resolved.categoryName, "Groceries")
        XCTAssertEqual(resolved.symbolName, "cart.fill")
        XCTAssertEqual(resolved.colorHex, "#166E74")
        XCTAssertEqual(resolved.accountName, "Everyday")
        XCTAssertEqual(resolved.currencyCode, "EUR")

        // No ids at all: readable words rather than blank labels, and the screen's own
        // display currency rather than nothing.
        let unlinked = try XCTUnwrap(viewModel.upcoming.first { $0.rule.name == "B unlinked" })
        XCTAssertEqual(unlinked.categoryName, "Uncategorized")
        XCTAssertEqual(unlinked.symbolName, "")
        XCTAssertEqual(unlinked.colorHex, "")
        XCTAssertEqual(unlinked.accountName, "Unassigned")
        XCTAssertEqual(unlinked.currencyCode, "GBP")

        // An id pointing at a category that is no longer there resolves the same way an
        // absent id does — a deleted category must not blank out the row.
        let dangling = try XCTUnwrap(viewModel.upcoming.first { $0.rule.name == "C dangling" })
        XCTAssertEqual(dangling.categoryName, "Uncategorized")
        XCTAssertEqual(dangling.accountName, "Unassigned")
    }

    // MARK: - Recent activity

    func testRecentActivityIsNewestFirstEvenWhenHandedOverAscending() {
        let viewModel = makeViewModel(
            now: now,
            transactions: [
                expense(1_00, day: 2),
                expense(2_00, day: 7),
                expense(3_00, day: 11)
            ]
        )

        // Handed over oldest-first: the view model re-sorts rather than trusting the
        // query's order, so re-sorting that `@Query` for some other reason cannot
        // silently invert this list.
        XCTAssertEqual(
            viewModel.recentActivity.map(\.date),
            [
                TestCalendar.date(2025, 3, 11),
                TestCalendar.date(2025, 3, 7),
                TestCalendar.date(2025, 3, 2)
            ]
        )
        XCTAssertTrue(viewModel.hasRecentActivity)
        XCTAssertFalse(makeViewModel(now: now).hasRecentActivity)
    }

    func testRecentActivityStopsAtItsLimit() {
        let entries = (1...(HomeViewModel.recentActivityLimit + 3)).map { day in
            expense(1_00 * day, day: day)
        }
        let viewModel = makeViewModel(now: now, transactions: entries)

        XCTAssertEqual(viewModel.recentActivity.count, HomeViewModel.recentActivityLimit)
        // Newest survives the cap: the most recent entry is the last day generated.
        XCTAssertEqual(
            viewModel.recentActivity.first?.date,
            TestCalendar.date(2025, 3, HomeViewModel.recentActivityLimit + 3)
        )
    }

    // MARK: - Hand-over

    func testASecondIdenticalHandOverChangesNothing() {
        let snapshots = HomeSnapshots(
            accounts: [usdAccount(id: everydayID, opening: 10_000)],
            categories: [SnapshotFixtures.makeCategory(id: groceriesID, name: "Groceries")],
            transactions: boundaryTransactions,
            rules: [rule(named: "Rent", day: 20, accountID: everydayID, categoryID: groceriesID)]
        )
        let viewModel = HomeViewModel(referenceDate: now, calendar: calendar)
        viewModel.replace(snapshots, now: now, calendar: calendar)

        let before = (
            totals: viewModel.currencyTotals,
            unassigned: viewModel.unassignedTotals,
            balances: viewModel.accountBalances,
            stripe: viewModel.stripeAccounts,
            hidden: viewModel.hiddenAccountCount,
            range: viewModel.monthRange,
            title: viewModel.monthTitle,
            summary: viewModel.monthSummary,
            currency: viewModel.displayCurrencyCode,
            upcoming: viewModel.upcoming,
            recent: viewModel.recentActivity
        )

        // `HomeView` hands these lists over from two modifiers — the `@Query` `onChange`
        // and the scene-phase one — and a foreground return re-sends the lists the query
        // modifier last sent. `replace` being idempotent is what makes that second send
        // free rather than an update loop.
        viewModel.replace(snapshots, now: now, calendar: calendar)

        XCTAssertEqual(viewModel.currencyTotals, before.totals)
        XCTAssertEqual(viewModel.unassignedTotals, before.unassigned)
        XCTAssertEqual(viewModel.accountBalances, before.balances)
        XCTAssertEqual(viewModel.stripeAccounts, before.stripe)
        XCTAssertEqual(viewModel.hiddenAccountCount, before.hidden)
        XCTAssertEqual(viewModel.monthRange, before.range)
        XCTAssertEqual(viewModel.monthTitle, before.title)
        XCTAssertEqual(viewModel.monthSummary, before.summary)
        XCTAssertEqual(viewModel.displayCurrencyCode, before.currency)
        XCTAssertEqual(viewModel.upcoming, before.upcoming)
        XCTAssertEqual(viewModel.recentActivity, before.recent)
        XCTAssertFalse(viewModel.hasNothingYet)
    }

    // MARK: - Fixtures

    /// Four entries placed on March's two boundaries: the first instant of the month and
    /// the last second of it are in, one second earlier and the first instant of April
    /// are out. `income 10_000`, `expenses 2_500`.
    private var boundaryTransactions: [TransactionSnapshot] {
        [
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 10_000),
                kind: .income,
                date: TestCalendar.date(2025, 3, 1)
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 2_500),
                kind: .expense,
                date: TestCalendar.date(2025, 3, 31, hour: 23, minute: 59, second: 59)
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 4_000),
                kind: .expense,
                date: TestCalendar.date(2025, 2, 28, hour: 23, minute: 59, second: 59)
            ),
            SnapshotFixtures.makeTransaction(
                amount: Money(minorUnits: 700),
                kind: .income,
                date: TestCalendar.date(2025, 4, 1)
            )
        ]
    }

    private func makeViewModel(
        now: Date,
        accounts: [AccountSnapshot] = [],
        categories: [CategorySnapshot] = [],
        transactions: [TransactionSnapshot] = [],
        rules: [RecurringRuleSnapshot] = [],
        calendar: Calendar? = nil
    ) -> HomeViewModel {
        let resolved = calendar ?? self.calendar
        let viewModel = HomeViewModel(referenceDate: now, calendar: resolved)
        viewModel.replace(
            HomeSnapshots(
                accounts: accounts,
                categories: categories,
                transactions: transactions,
                rules: rules
            ),
            now: now,
            calendar: resolved
        )
        return viewModel
    }

    /// `count` open accounts named and sorted `0…count - 1`.
    private func openAccounts(_ count: Int) -> [AccountSnapshot] {
        (0..<count).map { index in
            SnapshotFixtures.makeAccount(name: "Account \(index)", sortIndex: index)
        }
    }

    private func usdAccount(id: UUID, opening: Int = 0) -> AccountSnapshot {
        SnapshotFixtures.makeAccount(id: id, openingBalance: Money(minorUnits: opening))
    }

    private func income(_ minorUnits: Int, accountID: UUID? = nil, day: Int) -> TransactionSnapshot {
        SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: minorUnits),
            kind: .income,
            date: TestCalendar.date(2025, 3, day),
            accountID: accountID
        )
    }

    private func expense(_ minorUnits: Int, accountID: UUID? = nil, day: Int) -> TransactionSnapshot {
        SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: minorUnits),
            kind: .expense,
            date: TestCalendar.date(2025, 3, day),
            accountID: accountID
        )
    }

    /// A monthly rule anchored on `day` in March 2025 with `occurrenceIndex` still at
    /// zero, so its next due date *is* the anchor.
    private func rule(
        named name: String,
        day: Int,
        isActive: Bool = true,
        accountID: UUID? = nil,
        categoryID: UUID? = nil
    ) -> RecurringRuleSnapshot {
        SnapshotFixtures.makeRecurringRule(
            name: name,
            anchorDate: TestCalendar.date(2025, 3, day),
            isActive: isActive,
            accountID: accountID,
            categoryID: categoryID
        )
    }

    /// Asserts the stripe shows exactly the first `count` accounts by sort index.
    private func assertStripeShowsFirst(
        _ count: Int,
        on viewModel: HomeViewModel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(viewModel.stripeAccounts.count, count, file: file, line: line)
        XCTAssertEqual(
            viewModel.stripeAccounts.map(\.name),
            (0..<count).map { "Account \($0)" },
            file: file,
            line: line
        )
    }
}
