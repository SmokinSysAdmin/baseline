import XCTest
@testable import Baseline

/// Every expected value below is hand-computed from the calendar
/// definitions of the months involved (verified independently against
/// Python's `calendar` module -- see the tdd-guide agent report for which
/// specific dates were cross-checked) and is not derived by running
/// `MonthKey`'s implementation.
final class MonthKeyTests: XCTestCase {
    private let calendar = TestCalendar.utc

    // MARK: - next / previous rollover

    func testDecember2027NextRollsOverToJanuary2028() {
        let december = MonthKey(year: 2027, month: 12)
        XCTAssertEqual(december.next, MonthKey(year: 2028, month: 1))
    }

    func testJanuary2027PreviousRollsBackToDecember2026() {
        let january = MonthKey(year: 2027, month: 1)
        XCTAssertEqual(january.previous, MonthKey(year: 2026, month: 12))
    }

    func testNextThenPreviousIsIdentity() {
        let june = MonthKey(year: 2027, month: 6)
        XCTAssertEqual(june.next.previous, june)
    }

    // MARK: - Comparable

    func testDecember2026IsLessThanJanuary2027AcrossTheYearBoundary() {
        let december2026 = MonthKey(year: 2026, month: 12)
        let january2027 = MonthKey(year: 2027, month: 1)
        XCTAssertLessThan(december2026, january2027)
    }

    func testComparableOrdersWithinTheSameYear() {
        let march = MonthKey(year: 2027, month: 3)
        let november = MonthKey(year: 2027, month: 11)
        XCTAssertLessThan(march, november)
    }

    func testSortingAnArrayOfMonthKeysAcrossYears() {
        let unsorted = [
            MonthKey(year: 2027, month: 1),
            MonthKey(year: 2026, month: 12),
            MonthKey(year: 2027, month: 6),
        ]
        let expected = [
            MonthKey(year: 2026, month: 12),
            MonthKey(year: 2027, month: 1),
            MonthKey(year: 2027, month: 6),
        ]
        XCTAssertEqual(unsorted.sorted(), expected)
    }

    // MARK: - Equality / hashing

    func testEqualYearAndMonthAreEqual() {
        XCTAssertEqual(MonthKey(year: 2027, month: 3), MonthKey(year: 2027, month: 3))
    }

    func testDifferentMonthsAreNotEqual() {
        XCTAssertNotEqual(MonthKey(year: 2027, month: 3), MonthKey(year: 2027, month: 4))
    }

    func testEqualKeysCollapseInASet() {
        let set: Set<MonthKey> = [MonthKey(year: 2027, month: 3), MonthKey(year: 2027, month: 3)]
        XCTAssertEqual(set.count, 1)
    }

    // MARK: - init(date:calendar:)

    func testInitFromMidMonthDateExtractsYearAndMonth() {
        // 2027-03-15 is nowhere near a month boundary, so this pins the
        // basic extraction behavior with no edge case involved.
        let midMonth = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let key = MonthKey(date: midMonth, calendar: calendar)
        XCTAssertEqual(key, MonthKey(year: 2027, month: 3))
    }

    func testInitFromFirstDayOfMonthExtractsThatMonth() {
        let firstOfMonth = TestCalendar.date(2027, 3, 1, calendar: calendar)
        let key = MonthKey(date: firstOfMonth, calendar: calendar)
        XCTAssertEqual(key, MonthKey(year: 2027, month: 3))
    }

    // MARK: - contains

    func testContainsFirstInstantOfTheMonth() {
        let key = MonthKey(year: 2027, month: 3)
        let firstInstant = TestCalendar.date(2027, 3, 1, hour: 0, minute: 0, second: 0, calendar: calendar)
        XCTAssertTrue(key.contains(firstInstant, calendar: calendar))
    }

    func testContainsLastInstantOfTheMonth() {
        // March 2027 has 31 days, so 23:59:59 on the 31st is the last
        // representable second-granularity instant still inside March.
        let key = MonthKey(year: 2027, month: 3)
        let lastInstant = TestCalendar.date(2027, 3, 31, hour: 23, minute: 59, second: 59, calendar: calendar)
        XCTAssertTrue(key.contains(lastInstant, calendar: calendar))
    }

    func testDoesNotContainFirstInstantOfTheNextMonth() {
        // This is the defining half-open property applied to MonthKey:
        // the instant that starts April must not be considered part of
        // March, or the two months' ranges would overlap by one instant.
        let march = MonthKey(year: 2027, month: 3)
        let firstInstantOfApril = TestCalendar.date(2027, 4, 1, hour: 0, minute: 0, second: 0, calendar: calendar)
        XCTAssertFalse(march.contains(firstInstantOfApril, calendar: calendar))
    }

    func testDoesNotContainAnInstantBeforeTheMonth() {
        let march = MonthKey(year: 2027, month: 3)
        let lastInstantOfFebruary = TestCalendar.date(2027, 2, 28, hour: 23, minute: 59, second: 59, calendar: calendar)
        XCTAssertFalse(march.contains(lastInstantOfFebruary, calendar: calendar))
    }

    // MARK: - dateInterval: month lengths

    func testDateIntervalForA31DayMonth() throws {
        // March 2027: 31 days.
        let key = MonthKey(year: 2027, month: 3)
        let interval = try XCTUnwrap(key.dateInterval(calendar: calendar))
        XCTAssertEqual(interval.start, TestCalendar.date(2027, 3, 1, calendar: calendar))
        XCTAssertEqual(interval.end, TestCalendar.date(2027, 4, 1, calendar: calendar))
    }

    func testDateIntervalForA30DayMonth() throws {
        // April 2027: 30 days.
        let key = MonthKey(year: 2027, month: 4)
        let interval = try XCTUnwrap(key.dateInterval(calendar: calendar))
        XCTAssertEqual(interval.start, TestCalendar.date(2027, 4, 1, calendar: calendar))
        XCTAssertEqual(interval.end, TestCalendar.date(2027, 5, 1, calendar: calendar))
    }

    func testDateIntervalForFebruaryInANonLeapYearHas28Days() throws {
        // 2027 is not divisible by 4, so February 2027 has 28 days
        // (verified with Python's calendar.monthrange(2027, 2) == (0, 28)).
        let key = MonthKey(year: 2027, month: 2)
        let interval = try XCTUnwrap(key.dateInterval(calendar: calendar))
        XCTAssertEqual(interval.start, TestCalendar.date(2027, 2, 1, calendar: calendar))
        XCTAssertEqual(interval.end, TestCalendar.date(2027, 3, 1, calendar: calendar))
    }

    func testDateIntervalForFebruaryInALeapYearHas29Days() throws {
        // 2028 is divisible by 4 (and not by 100), so February 2028 has 29
        // days (verified with Python's calendar.isleap(2028) == True and
        // calendar.monthrange(2028, 2) == (1, 29)).
        let key = MonthKey(year: 2028, month: 2)
        let interval = try XCTUnwrap(key.dateInterval(calendar: calendar))
        XCTAssertEqual(interval.start, TestCalendar.date(2028, 2, 1, calendar: calendar))
        XCTAssertEqual(interval.end, TestCalendar.date(2028, 3, 1, calendar: calendar))
    }

    // MARK: - Out-of-range construction (documented clamping behavior)

    func testConstructingWithMonthZeroClampsToJanuary() {
        XCTAssertEqual(MonthKey(year: 2027, month: 0).month, 1)
    }

    func testConstructingWithMonthThirteenClampsToDecember() {
        XCTAssertEqual(MonthKey(year: 2027, month: 13).month, 12)
    }
}
