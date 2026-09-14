import XCTest
@testable import Baseline

/// Behavioral coverage for `RecurrenceScheduler`'s three public methods.
///
/// Every expected date below is hand-computed from the anchor plus a plain
/// whole-unit offset (no month-end clamping, no leap years, no DST
/// transitions are involved in this file -- those are the highest-value,
/// hardest-to-get-right cases and are deliberately isolated in
/// `RecurrenceMonthEndTests` instead) and cross-checked with Python's
/// `datetime`/`calendar` modules, not derived by running the scheduler
/// itself.
final class RecurrenceSchedulerTests: XCTestCase {
    private let scheduler = RecurrenceScheduler()
    private let calendar = TestCalendar.utc

    // MARK: - date(forOccurrenceIndex:): index 0 is always the anchor

    func testOccurrenceIndexZeroReturnsTheAnchorItselfForEveryCadence() {
        let anchor = TestCalendar.date(2027, 3, 15, calendar: calendar)
        for cadence in RecurrenceCadence.allCases {
            let result = scheduler.date(forOccurrenceIndex: 0, anchor: anchor, cadence: cadence, calendar: calendar)
            XCTAssertEqual(result, anchor, "cadence \(cadence) did not return the anchor for index 0")
        }
    }

    // MARK: - date(forOccurrenceIndex:): per-cadence index-1 spacing

    func testWeeklyIndexOneIsSevenDaysAfterTheAnchor() {
        // 2027-03-01 + 7 days = 2027-03-08 (plain arithmetic, no month
        // boundary complication: March 2027 has 31 days).
        let anchor = TestCalendar.date(2027, 3, 1, calendar: calendar)
        let expected = TestCalendar.date(2027, 3, 8, calendar: calendar)
        let result = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .weekly, calendar: calendar)
        XCTAssertEqual(result, expected)
    }

    func testBiweeklyIndexOneIsFourteenDaysAfterTheAnchor() {
        // 2027-03-01 + 14 days = 2027-03-15.
        let anchor = TestCalendar.date(2027, 3, 1, calendar: calendar)
        let expected = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let result = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .biweekly, calendar: calendar)
        XCTAssertEqual(result, expected)
    }

    func testMonthlyIndexOneIsOneMonthAfterTheAnchor() {
        // 2027-03-15 + 1 month = 2027-04-15 (the 15th exists in every
        // month, so no clamping is involved).
        let anchor = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let expected = TestCalendar.date(2027, 4, 15, calendar: calendar)
        let result = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .monthly, calendar: calendar)
        XCTAssertEqual(result, expected)
    }

    func testYearlyIndexOneIsOneYearAfterTheAnchor() {
        // 2027-03-15 + 1 year = 2028-03-15.
        let anchor = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let expected = TestCalendar.date(2028, 3, 15, calendar: calendar)
        let result = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .yearly, calendar: calendar)
        XCTAssertEqual(result, expected)
    }

    // MARK: - date(forOccurrenceIndex:): negative index

    func testNegativeIndexReturnsTheCorrectlyComputedPastDateNotNil() {
        // Deliberate, documented choice (see RecurrenceScheduler's doc
        // comment on this method): a negative index is not special-cased,
        // it is just handed to the same anchor-relative arithmetic, so this
        // asserts a real past date rather than nil.
        // 2027-03-15 - 1 month = 2027-02-15.
        let anchor = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let expected = TestCalendar.date(2027, 2, 15, calendar: calendar)
        let result = scheduler.date(forOccurrenceIndex: -1, anchor: anchor, cadence: .monthly, calendar: calendar)
        XCTAssertEqual(result, expected)
    }

    // MARK: - dueOccurrences: asOf boundaries

    func testDueOccurrencesBeforeTheAnchorIsEmpty() {
        // Anchor 2027-01-15, asOf one day earlier: even occurrence 0 (the
        // anchor itself) is not yet due.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let asOf = TestCalendar.date(2027, 1, 14, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor)
        let due = scheduler.dueOccurrences(rule: rule, asOf: asOf, calendar: calendar, limit: 10)
        XCTAssertEqual(due, [])
    }

    func testDueOccurrencesIncludesAnOccurrenceExactlyAtAsOf() {
        // The asOf boundary is inclusive: a bill due today must be postable
        // today, not tomorrow.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor)
        let due = scheduler.dueOccurrences(rule: rule, asOf: anchor, calendar: calendar, limit: 10)
        XCTAssertEqual(due.map(\.index), [0])
        XCTAssertEqual(due.map(\.date), [anchor])
    }

    // MARK: - dueOccurrences: resuming from a non-zero cursor

    func testDueOccurrencesStartingFromANonZeroIndexDoesNotReemitAlreadyPostedOccurrences() {
        // Anchor 2027-01-15 monthly: index 0 = Jan 15, index 1 = Feb 15,
        // index 2 = Mar 15, index 3 = Apr 15, index 4 = May 15. With
        // occurrenceIndex == 2 (0 and 1 already posted) and asOf covering
        // up to (but not including) index 5 (Jun 15), the result must start
        // at index 2, never re-emitting 0 or 1.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let asOf = TestCalendar.date(2027, 6, 1, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, occurrenceIndex: 2)
        let due = scheduler.dueOccurrences(rule: rule, asOf: asOf, calendar: calendar, limit: 10)
        XCTAssertEqual(due.map(\.index), [2, 3, 4])
        XCTAssertEqual(
            due.map(\.date),
            [
                TestCalendar.date(2027, 3, 15, calendar: calendar),
                TestCalendar.date(2027, 4, 15, calendar: calendar),
                TestCalendar.date(2027, 5, 15, calendar: calendar),
            ]
        )
    }

    // MARK: - dueOccurrences: limit caps at the earliest occurrences

    func testDueOccurrencesWithAFarFutureAsOfIsCappedAtLimitAndReturnsTheEarliestOccurrences() {
        // Anchor 2027-01-15 monthly, asOf far in the future: with limit 3,
        // exactly the three earliest occurrences (index 0, 1, 2) must come
        // back, never the three latest possible before some huge asOf.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let farFutureAsOf = TestCalendar.date(2030, 1, 1, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor)
        let due = scheduler.dueOccurrences(rule: rule, asOf: farFutureAsOf, calendar: calendar, limit: 3)
        XCTAssertEqual(due.map(\.index), [0, 1, 2])
        XCTAssertEqual(
            due.map(\.date),
            [
                TestCalendar.date(2027, 1, 15, calendar: calendar),
                TestCalendar.date(2027, 2, 15, calendar: calendar),
                TestCalendar.date(2027, 3, 15, calendar: calendar),
            ]
        )
    }

    // MARK: - dueOccurrences: inactive rule

    func testDueOccurrencesForAnInactiveRuleIsEmpty() {
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let farFutureAsOf = TestCalendar.date(2030, 1, 1, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, isActive: false)
        let due = scheduler.dueOccurrences(rule: rule, asOf: farFutureAsOf, calendar: calendar, limit: 10)
        XCTAssertEqual(due, [])
    }

    // MARK: - dueOccurrences: endDate

    func testDueOccurrencesStopsAtEndDateAndExcludesOccurrencesAfterIt() {
        // Anchor 2027-01-15 monthly: index 0 = Jan 15, index 1 = Feb 15,
        // index 2 = Mar 15. endDate = 2027-03-01 falls strictly between
        // index 1 and index 2, so index 2 (and everything after) must be
        // excluded even though asOf is far later.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let endDate = TestCalendar.date(2027, 3, 1, calendar: calendar)
        let asOf = TestCalendar.date(2027, 12, 31, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, endDate: endDate)
        let due = scheduler.dueOccurrences(rule: rule, asOf: asOf, calendar: calendar, limit: 10)
        XCTAssertEqual(due.map(\.index), [0, 1])
        XCTAssertEqual(
            due.map(\.date),
            [
                TestCalendar.date(2027, 1, 15, calendar: calendar),
                TestCalendar.date(2027, 2, 15, calendar: calendar),
            ]
        )
    }

    // MARK: - dueOccurrences: ordering invariant

    func testDueOccurrencesAreAscendingAndContiguousInIndex() {
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let asOf = TestCalendar.date(2030, 1, 1, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, occurrenceIndex: 1)
        let due = scheduler.dueOccurrences(rule: rule, asOf: asOf, calendar: calendar, limit: 4)
        let indices = due.map(\.index)
        XCTAssertEqual(indices, [1, 2, 3, 4])
        for (earlier, later) in zip(due, due.dropFirst()) {
            XCTAssertLessThan(earlier.date, later.date)
        }
    }

    // MARK: - occurrenceKey format

    func testOccurrenceKeyFormatIsRuleUUIDHashIndex() {
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor)
        let due = scheduler.dueOccurrences(rule: rule, asOf: anchor, calendar: calendar, limit: 1)
        let occurrence = due[0]
        XCTAssertEqual(occurrence.occurrenceKey, "\(rule.id.uuidString)#0")
    }

    // MARK: - nextDueDate

    func testNextDueDateEqualsTheDateAtTheRulesCurrentOccurrenceIndex() {
        // Anchor 2027-01-15 monthly, occurrenceIndex 3: 2027-01-15 + 3
        // months = 2027-04-15.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let expected = TestCalendar.date(2027, 4, 15, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, occurrenceIndex: 3)
        XCTAssertEqual(scheduler.nextDueDate(rule: rule, calendar: calendar), expected)
    }

    func testNextDueDateIsNilForAnInactiveRule() {
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(cadence: .monthly, anchorDate: anchor, isActive: false)
        XCTAssertNil(scheduler.nextDueDate(rule: rule, calendar: calendar))
    }

    func testNextDueDateIsNilWhenTheCurrentOccurrenceIsPastTheEndDate() {
        // Anchor 2027-01-15 monthly, occurrenceIndex 2 -> 2027-03-15, but
        // endDate 2027-02-01 falls before that, so the rule has effectively
        // ended.
        let anchor = TestCalendar.date(2027, 1, 15, calendar: calendar)
        let endDate = TestCalendar.date(2027, 2, 1, calendar: calendar)
        let rule = SnapshotFixtures.makeRecurringRule(
            cadence: .monthly,
            anchorDate: anchor,
            occurrenceIndex: 2,
            endDate: endDate
        )
        XCTAssertNil(scheduler.nextDueDate(rule: rule, calendar: calendar))
    }
}
