import XCTest
@testable import Baseline

/// Mirrors `web/src/domain/envelopes.test.ts`: the phone and the website must
/// agree on every envelope balance.
final class EnvelopeCalculatorTests: XCTestCase {

    private let calendar = TestCalendar.utc
    private let groceries = CategorySnapshot(id: UUID(), name: "Groceries", kind: .expense)
    private let fun = CategorySnapshot(id: UUID(), name: "Fun", kind: .expense)

    // MARK: - Helpers

    /// Noon on `day`, as imported lines are stored.
    private func on(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        TestCalendar.date(year, month, day, hour: hour, calendar: calendar)
    }

    private func spend(
        _ cents: Int, _ date: Date, kind: TransactionKind = .expense,
        category: UUID? = nil, reconciled: Bool = true
    ) -> TransactionSnapshot {
        TransactionSnapshot(
            amount: Money(minorUnits: cents), kind: kind, date: date,
            categoryID: category ?? groceries.id, isReconciled: reconciled
        )
    }

    private func start(_ cents: Int, _ asOf: String, at: Date? = nil, category: UUID? = nil) -> EnvelopeEntrySnapshot {
        EnvelopeEntrySnapshot(
            categoryID: category ?? groceries.id, kind: .start, amountMinorUnits: cents, asOf: asOf,
            occurredAt: at ?? on(2026, 12, 15, hour: 15)
        )
    }

    private func adjust(_ cents: Int, at: Date) -> EnvelopeEntrySnapshot {
        EnvelopeEntrySnapshot(categoryID: groceries.id, kind: .adjust, amountMinorUnits: cents, occurredAt: at)
    }

    private func envelope(_ entries: [EnvelopeEntrySnapshot], _ transactions: [TransactionSnapshot]) -> Envelope {
        EnvelopeCalculator.envelope(for: groceries, entries: entries, transactions: transactions, calendar: calendar)
    }

    // MARK: - One envelope

    func testHasNoBalanceUntilAnAmountIsSet() {
        XCTAssertNil(envelope([], [spend(1000, on(2026, 12, 20))]).available)
    }

    func testOnlySpendingAfterTheStartDayComesOut() {
        let result = envelope([start(45000, "2026-12-15")], [
            spend(9999, on(2026, 12, 15)),   // the same day: already accounted for
            spend(4250, on(2026, 12, 16)),
            spend(1000, on(2026, 12, 20)),
        ])
        XCTAssertEqual(result.available, 39750)
        XCTAssertEqual(result.spent, 5250)
        XCTAssertEqual(result.asOf, "2026-12-15")
    }

    func testIgnoresLinesNotYetReconciled() {
        let result = envelope([start(10000, "2026-12-15")], [spend(4000, on(2026, 12, 16), reconciled: false)])
        XCTAssertEqual(result.available, 10000)
    }

    func testTakesRefundsBackInAndIgnoresOtherCategoriesAndTransfers() {
        let result = envelope([start(10000, "2026-12-15")], [
            spend(3000, on(2026, 12, 16)),
            spend(1200, on(2026, 12, 17), kind: .income),
            spend(5000, on(2026, 12, 17), category: fun.id),
            spend(7000, on(2026, 12, 18), kind: .transferOut),
        ])
        XCTAssertEqual(result.available, 8200)
        XCTAssertEqual(result.spent, 3000)
        XCTAssertEqual(result.refunded, 1200)
    }

    func testAddsAndTakesOutMoneyAndGoesNegativeWhenOverspent() {
        let result = envelope(
            [start(5000, "2026-12-15"), adjust(2000, at: on(2026, 12, 16, hour: 9)), adjust(-1000, at: on(2026, 12, 17, hour: 9))],
            [spend(9000, on(2026, 12, 18))]
        )
        XCTAssertEqual(result.available, -3000)
        XCTAssertEqual(result.added, 1000)
    }

    func testANewStartingAmountDropsWhatCameBefore() {
        let result = envelope(
            [start(5000, "2026-12-15"), adjust(2000, at: on(2026, 12, 16, hour: 9)),
             start(30000, "2026-12-20", at: on(2026, 12, 20, hour: 15))],
            [spend(1000, on(2026, 12, 18)), spend(500, on(2026, 12, 21))]
        )
        XCTAssertEqual(result.available, 29500)
        XCTAssertEqual(result.asOf, "2026-12-20")
        XCTAssertEqual(result.added, 0)
        XCTAssertEqual(result.spent, 500)
    }

    func testCarriesOverFromMonthToMonth() {
        let result = envelope(
            [start(10000, "2026-11-30", at: on(2026, 11, 30, hour: 15))],
            [spend(2000, on(2026, 12, 1)), spend(3000, on(2027, 1, 3))]
        )
        XCTAssertEqual(result.available, 5000)
    }

    func testEntriesSavedAtTheSameMomentPutTheStartFirst() {
        let moment = on(2026, 12, 15, hour: 15)
        let result = envelope([adjust(500, at: moment), start(1000, "2026-12-15", at: moment)], [])
        XCTAssertEqual(result.available, 1500)
    }

    func testHistoryIsNewestFirstFromTheStart() {
        let first = start(5000, "2026-12-15")
        let later = adjust(700, at: on(2026, 12, 16))
        XCTAssertEqual(envelope([later, first], []).history.map(\.id), [later.id, first.id])
    }

    // MARK: - The list

    func testHoldsSpendingCategoriesButNotIncomeFallbackOrArchived() {
        let gifts = CategorySnapshot(id: UUID(), name: "Gifts", kind: .both)
        let categories = [
            groceries,
            CategorySnapshot(id: UUID(), name: "Pay", kind: .income),
            gifts,
            CategorySnapshot(id: UUID(), name: "Uncategorized", kind: .both, isSystem: true),
            CategorySnapshot(id: UUID(), name: "Old", kind: .expense, isArchived: true),
        ]
        let list = EnvelopeCalculator.envelopes(
            categories: categories, entries: [start(1000, "2026-12-15")], transactions: [], calendar: calendar
        )
        XCTAssertEqual(list.map(\.category.id), [groceries.id, gifts.id])
        XCTAssertEqual(EnvelopeCalculator.total(list), 1000)
    }

    func testTheDayIsTheCalendarsDay() {
        XCTAssertEqual(EnvelopeCalculator.day(on(2026, 12, 31, hour: 23), calendar: calendar), "2026-12-31")
        XCTAssertEqual(EnvelopeCalculator.day(on(2027, 1, 1, hour: 0), calendar: calendar), "2027-01-01")
    }

    // MARK: - Left to put in envelopes

    func testLeftToAssignIsNetWorthMinusWhatIsSetAside() {
        let list = EnvelopeCalculator.envelopes(
            categories: [groceries, fun],
            entries: [start(1_132_500, "2026-12-01"), start(23, "2026-12-01", category: fun.id)],
            transactions: [], calendar: calendar
        )
        XCTAssertEqual(EnvelopeCalculator.leftToAssign(netWorth: 1_132_525, envelopes: list), 2)
    }

    func testAnOverspentEnvelopeCountsAsNothingSetAside() {
        let gifts = CategorySnapshot(id: UUID(), name: "Gifts", kind: .expense)
        let list = EnvelopeCalculator.envelopes(
            categories: [groceries, fun, gifts],
            entries: [start(50_000, "2026-12-01"), start(-4_000, "2026-12-01", category: fun.id)],
            transactions: [], calendar: calendar
        )
        XCTAssertEqual(EnvelopeCalculator.leftToAssign(netWorth: 60_000, envelopes: list), 10_000)
    }

    func testLeftToAssignIsNegativeWhenMoreIsSetAsideThanThereIs() {
        let list = EnvelopeCalculator.envelopes(
            categories: [groceries], entries: [start(50_000, "2026-12-01")], transactions: [], calendar: calendar
        )
        XCTAssertEqual(EnvelopeCalculator.leftToAssign(netWorth: 40_000, envelopes: list), -10_000)
    }
}
