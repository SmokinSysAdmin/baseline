import XCTest
@testable import Baseline

/// Every expected boundary below is hand-computed from calendar facts
/// (month lengths, leap years, weekday of the chosen anchor dates, and the
/// 2027 US daylight-saving transition date) and cross-checked with Python's
/// `calendar`/`zoneinfo` modules -- not derived by running
/// `DateRangeFactory` itself.
final class DateRangeFactoryTests: XCTestCase {
    private let factory = DateRangeFactory()
    private let utc = TestCalendar.utc

    // MARK: - .month

    func testMonthContaining31DayMonth() {
        // 2027-03-15 is inside March 2027, a 31-day month.
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 3, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2027, 4, 1, calendar: utc))
    }

    func testMonthContaining30DayMonth() {
        // April 2027 has 30 days.
        let date = TestCalendar.date(2027, 4, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 4, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2027, 5, 1, calendar: utc))
    }

    func testMonthContainingDecemberCrossesTheYearBoundary() {
        // December 2027 has 31 days and its end instant is 2028-01-01,
        // crossing into the following year.
        let date = TestCalendar.date(2027, 12, 10, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 12, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2028, 1, 1, calendar: utc))
    }

    func testMonthContainingFebruaryInALeapYearHas29Days() {
        // 2028 is a leap year: calendar.isleap(2028) == True (Python).
        let date = TestCalendar.date(2028, 2, 10, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2028, 2, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2028, 3, 1, calendar: utc))
    }

    func testMonthContainingFebruaryInANonLeapYearHas28Days() {
        let date = TestCalendar.date(2027, 2, 10, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 2, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2027, 3, 1, calendar: utc))
    }

    // MARK: - .week (firstWeekday sensitivity)

    func testWeekWithSundayFirstWeekday() {
        // 2027-03-15 is a Monday (verified with Python:
        // date(2027, 3, 15).strftime("%A") == "Monday"). With
        // firstWeekday == 1 (Sunday), the week containing a Monday starts
        // on the previous day: Sunday 2027-03-14.
        let calendar = TestCalendar.utcSundayFirst
        let date = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let range = factory.range(for: .week, containing: date, calendar: calendar)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 3, 14, calendar: calendar))
        XCTAssertEqual(range.end, TestCalendar.date(2027, 3, 21, calendar: calendar))
    }

    func testWeekWithMondayFirstWeekday() {
        // Same anchor date, 2027-03-15 (a Monday), but firstWeekday == 2
        // (Monday): the week containing a Monday starts on that same day.
        let calendar = TestCalendar.utcMondayFirst
        let date = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let range = factory.range(for: .week, containing: date, calendar: calendar)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 3, 15, calendar: calendar))
        XCTAssertEqual(range.end, TestCalendar.date(2027, 3, 22, calendar: calendar))
    }

    func testSundayFirstAndMondayFirstProduceDifferentWeeksForTheSameDate() {
        // Pins that the two firstWeekday configurations really do disagree
        // for an identical input date -- the app's week-start preference is
        // not yet fixed, so both behaviors must be locked down independently.
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        let sundayFirst = factory.range(for: .week, containing: date, calendar: TestCalendar.utcSundayFirst)
        let mondayFirst = factory.range(for: .week, containing: date, calendar: TestCalendar.utcMondayFirst)
        XCTAssertNotEqual(sundayFirst.start, mondayFirst.start)
    }

    // MARK: - .year

    func testYearContainingAnyDateInThatYear() {
        let date = TestCalendar.date(2027, 7, 4, calendar: utc)
        let range = factory.range(for: .year, containing: date, calendar: utc)
        XCTAssertEqual(range.start, TestCalendar.date(2027, 1, 1, calendar: utc))
        XCTAssertEqual(range.end, TestCalendar.date(2028, 1, 1, calendar: utc))
    }

    // MARK: - shifted: identity

    func testShiftedByZeroIsIdentityForEachScope() {
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        for scope in DateRangeScope.allCases {
            let range = factory.range(for: scope, containing: date, calendar: utc)
            let shifted = factory.shifted(range, by: 0, scope: scope, calendar: utc)
            XCTAssertEqual(shifted, range, "scope \(scope) was not identity for a zero-step shift")
        }
    }

    // MARK: - shifted: .week

    func testWeekShiftedForwardByOne() {
        let calendar = TestCalendar.utcSundayFirst
        let date = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let range = factory.range(for: .week, containing: date, calendar: calendar)
        let shifted = factory.shifted(range, by: 1, scope: .week, calendar: calendar)
        XCTAssertEqual(shifted.start, TestCalendar.date(2027, 3, 21, calendar: calendar))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 3, 28, calendar: calendar))
    }

    func testWeekShiftedBackwardByOne() {
        let calendar = TestCalendar.utcSundayFirst
        let date = TestCalendar.date(2027, 3, 15, calendar: calendar)
        let range = factory.range(for: .week, containing: date, calendar: calendar)
        let shifted = factory.shifted(range, by: -1, scope: .week, calendar: calendar)
        XCTAssertEqual(shifted.start, TestCalendar.date(2027, 3, 7, calendar: calendar))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 3, 14, calendar: calendar))
    }

    // MARK: - shifted: .month

    func testMonthShiftedForwardByOne() {
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: 1, scope: .month, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2027, 4, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 5, 1, calendar: utc))
    }

    func testMonthShiftedBackwardByOne() {
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: -1, scope: .month, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2027, 2, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 3, 1, calendar: utc))
    }

    func testMonthShiftedForwardFromDecemberRollsIntoTheNextYear() {
        let date = TestCalendar.date(2027, 12, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: 1, scope: .month, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2028, 1, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2028, 2, 1, calendar: utc))
    }

    func testMonthShiftedForwardFromJanuary31LandsOnTheWholeOfFebruaryNotA31DaySpan() {
        // This specifically guards against the classic "add a month to the
        // 31st" bug: Foundation's calendar arithmetic on the raw day (31)
        // would overflow past a 28-day February into March. Because
        // `shifted` adds the month unit to the RANGE'S START (always day 1,
        // never day 31) and then re-derives the interval, the result must
        // be exactly Feb 2027 (28 days), not a spillover into March.
        let date = TestCalendar.date(2027, 1, 31, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: 1, scope: .month, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2027, 2, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 3, 1, calendar: utc))
    }

    func testMonthShiftedByTwelveLandsOnTheSameMonthNextYear() {
        let date = TestCalendar.date(2027, 3, 15, calendar: utc)
        let range = factory.range(for: .month, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: 12, scope: .month, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2028, 3, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2028, 4, 1, calendar: utc))
    }

    // MARK: - shifted: .year

    func testYearShiftedForwardByOne() {
        let date = TestCalendar.date(2027, 7, 4, calendar: utc)
        let range = factory.range(for: .year, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: 1, scope: .year, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2028, 1, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2029, 1, 1, calendar: utc))
    }

    func testYearShiftedBackwardByOne() {
        let date = TestCalendar.date(2027, 7, 4, calendar: utc)
        let range = factory.range(for: .year, containing: date, calendar: utc)
        let shifted = factory.shifted(range, by: -1, scope: .year, calendar: utc)
        XCTAssertEqual(shifted.start, TestCalendar.date(2026, 1, 1, calendar: utc))
        XCTAssertEqual(shifted.end, TestCalendar.date(2027, 1, 1, calendar: utc))
    }

    // MARK: - DST safety (America/Chicago)

    func testMonthSpanningSpringForwardStartsAndEndsAtLocalMidnightNotOneAM() {
        // The 2027 US spring-forward transition is 2027-03-14 (verified
        // with Python's zoneinfo: the UTC offset for America/Chicago goes
        // from -06:00 to -05:00 between 2027-03-14T00:00 and T03:00 local,
        // i.e. the second Sunday in March). March 2027 as a whole spans
        // that transition.
        //
        // If this range were computed by adding a fixed number of seconds
        // instead of a calendar month, the DST jump would shift the
        // computed boundary by an hour relative to true local midnight.
        // Expected instants (also confirmed via Python's zoneinfo):
        //   local midnight 2027-03-01 (CST, UTC-6) == 2027-03-01T06:00:00Z
        //   local midnight 2027-04-01 (CDT, UTC-5) == 2027-04-01T05:00:00Z
        let chicago = TestCalendar.chicago
        let date = TestCalendar.date(2027, 3, 15, calendar: chicago)
        let range = factory.range(for: .month, containing: date, calendar: chicago)

        let expectedStart = TestCalendar.date(2027, 3, 1, hour: 6, calendar: utc)
        let expectedEnd = TestCalendar.date(2027, 4, 1, hour: 5, calendar: utc)
        XCTAssertEqual(range.start, expectedStart)
        XCTAssertEqual(range.end, expectedEnd)

        // Independently confirm those instants really are local midnight
        // (hour == 0) when read back out through the Chicago calendar --
        // proving the boundary tracks local midnight across the DST jump
        // rather than drifting to 1am (or 11pm) as a fixed-second offset
        // would.
        XCTAssertEqual(chicago.component(.hour, from: range.start), 0)
        XCTAssertEqual(chicago.component(.hour, from: range.end), 0)
    }

    func testWeekContainingTheSpringForwardTransitionDayStartsAtLocalMidnight() {
        // Week (Sunday-first) containing 2027-03-16 (a Tuesday) starts on
        // Sunday 2027-03-14 -- the very day of the spring-forward
        // transition itself. Local midnight on the 14th is still CST
        // (before the 2am jump), so it is UTC-6:
        //   2027-03-14T00:00 local (CST) == 2027-03-14T06:00:00Z
        // The following Sunday, 2027-03-21, is already CDT (UTC-5):
        //   2027-03-21T00:00 local (CDT) == 2027-03-21T05:00:00Z
        var chicagoSundayFirst = TestCalendar.chicago
        chicagoSundayFirst.firstWeekday = 1
        let date = TestCalendar.date(2027, 3, 16, calendar: chicagoSundayFirst)
        let range = factory.range(for: .week, containing: date, calendar: chicagoSundayFirst)

        let expectedStart = TestCalendar.date(2027, 3, 14, hour: 6, calendar: utc)
        let expectedEnd = TestCalendar.date(2027, 3, 21, hour: 5, calendar: utc)
        XCTAssertEqual(range.start, expectedStart)
        XCTAssertEqual(range.end, expectedEnd)
        XCTAssertEqual(chicagoSundayFirst.component(.hour, from: range.start), 0)
        XCTAssertEqual(chicagoSundayFirst.component(.hour, from: range.end), 0)
    }
}
