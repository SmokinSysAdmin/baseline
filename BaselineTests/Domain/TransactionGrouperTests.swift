import XCTest
@testable import Baseline

/// Every section's `day` and `net` below is hand-computed directly from the
/// fixture dates and signed amounts (`TransactionKind.sign`: `+1` income,
/// `-1` expense), never derived by running `TransactionGrouper` itself.
final class TransactionGrouperTests: XCTestCase {
    private let grouper = TransactionGrouper()
    private let calendar = TestCalendar.utc

    // MARK: - Empty input

    func testEmptyInputProducesNoSections() {
        let result = grouper.groupedByDay([], calendar: calendar)
        XCTAssertTrue(result.isEmpty)
    }

    // MARK: - Single transaction

    func testOneTransactionProducesOneSectionWithMatchingNet() {
        // A single $5.00 expense nets to -$5.00 for its day.
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 500), kind: .expense,
            date: TestCalendar.date(2027, 5, 10, hour: 9, calendar: calendar)
        )
        let result = grouper.groupedByDay([transaction], calendar: calendar)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].transactions, [transaction])
        XCTAssertEqual(result[0].net, transaction.signedAmount)
        XCTAssertEqual(result[0].net, Money(minorUnits: -500))
    }

    // MARK: - Same calendar day, different times -> one section

    func testTwoTransactionsOnTheSameCalendarDayAtDifferentTimesShareOneSection() {
        let morning = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 100), kind: .expense,
            date: TestCalendar.date(2027, 5, 10, hour: 8, calendar: calendar)
        )
        let evening = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 200), kind: .expense,
            date: TestCalendar.date(2027, 5, 10, hour: 21, calendar: calendar)
        )
        let result = grouper.groupedByDay([morning, evening], calendar: calendar)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].transactions.count, 2)
        XCTAssertEqual(result[0].day, TestCalendar.date(2027, 5, 10, calendar: calendar))
    }

    // MARK: - Different days -> separate sections, newest first

    func testTransactionsOnDifferentDaysProduceSeparateSectionsNewestFirst() {
        let earlier = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 100), kind: .expense,
            date: TestCalendar.date(2027, 5, 10, calendar: calendar)
        )
        let later = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 200), kind: .expense,
            date: TestCalendar.date(2027, 5, 12, calendar: calendar)
        )
        // Deliberately passed in chronological order to prove the grouper,
        // not the caller, is responsible for the newest-first ordering.
        let result = grouper.groupedByDay([earlier, later], calendar: calendar)

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].day, TestCalendar.date(2027, 5, 12, calendar: calendar))
        XCTAssertEqual(result[1].day, TestCalendar.date(2027, 5, 10, calendar: calendar))
    }

    // MARK: - Net mixes income and expense correctly

    func testSectionsNetMixesIncomeAndExpenseCorrectly() {
        // +$1.00 income - $0.30 expense = +$0.70 net.
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 100), kind: .income,
            date: TestCalendar.date(2027, 5, 10, hour: 9, calendar: calendar)
        )
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 30), kind: .expense,
            date: TestCalendar.date(2027, 5, 10, hour: 18, calendar: calendar)
        )
        let result = grouper.groupedByDay([income, expense], calendar: calendar)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].net, Money(minorUnits: 70))
    }

    // MARK: - day equals the calendar's start of day

    func testDayValueEqualsTheCalendarsStartOfDay() {
        let transaction = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 100), kind: .expense,
            date: TestCalendar.date(2027, 6, 1, hour: 15, minute: 30, calendar: calendar)
        )
        let result = grouper.groupedByDay([transaction], calendar: calendar)
        let expectedStartOfDay = calendar.startOfDay(for: transaction.date)

        XCTAssertEqual(result[0].day, expectedStartOfDay)
        XCTAssertEqual(result[0].day, TestCalendar.date(2027, 6, 1, calendar: calendar))
    }

    // MARK: - Same-instant tiebreak is stable (by id, descending)

    func testTwoTransactionsAtTheExactSameInstantAreOrderedDeterministicallyByID() {
        // Fixed, literal UUIDs so the expected order can be hand-verified:
        // "B..." sorts after "A..." lexicographically, and the documented
        // tiebreak is descending by `id.uuidString`, so "B..." must come
        // first.
        let idA = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let idB = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let sameInstant = TestCalendar.date(2027, 5, 10, hour: 12, calendar: calendar)
        let transactionA = SnapshotFixtures.makeTransaction(id: idA, amount: Money(minorUnits: 100), kind: .expense, date: sameInstant)
        let transactionB = SnapshotFixtures.makeTransaction(id: idB, amount: Money(minorUnits: 100), kind: .expense, date: sameInstant)

        let result = grouper.groupedByDay([transactionA, transactionB], calendar: calendar)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].transactions.map { $0.id }, [idB, idA])
    }
}
