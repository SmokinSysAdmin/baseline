import XCTest
@testable import Baseline

/// The regression suite for `RecurrenceScheduler`'s anchor-based
/// computation, and the highest-value test file in this project.
///
/// Every expected date below was independently verified with Python before
/// being written as a literal here -- month lengths and leap years with
/// `calendar.monthrange`/`calendar.isleap`, and the 2027 US
/// daylight-saving-time transition instant with `zoneinfo` -- never derived
/// by running `RecurrenceScheduler` itself. Specifically:
///
/// - `calendar.isleap(2027) == False`, `calendar.isleap(2028) == True`,
///   `calendar.isleap(2029) == False`, `calendar.isleap(2032) == True`.
/// - `calendar.monthrange(2027, 2) == (?, 28)` (February 2027 has 28 days).
/// - `calendar.monthrange(2028, 2) == (?, 29)` (February 2028 has 29 days).
/// - The America/Chicago spring-forward transition in 2027 is at
///   2027-03-14T02:00 local time (clocks jump to 03:00); confirmed by
///   sampling `zoneinfo.ZoneInfo("America/Chicago")` UTC offsets across
///   2027-03-14, which shows the offset changing from UTC-6 to UTC-5 at
///   that hour.
final class RecurrenceMonthEndTests: XCTestCase {
    private let scheduler = RecurrenceScheduler()
    private let utc = TestCalendar.utc

    // MARK: - The headline drift regression: monthly anchored on the 31st

    func testMonthlyAnchoredJanuary31_2027_TheDriftRegression() {
        // Anchor 2027-01-31. 2027 is not a leap year, so:
        //   index 0: Jan 31 -> Jan 31 (the anchor itself)
        //   index 1: Jan 31 + 1 month -> Feb 28 (clamped: February 2027 has
        //            only 28 days)
        //   index 2: Jan 31 + 2 months -> Mar 31
        //
        // The regression this guards against: an implementation that steps
        // forward from the *previous computed occurrence* instead of from
        // the anchor would compute index 2 as "Feb 28 + 1 month", which
        // Foundation resolves to Mar 28 -- the 31st is gone forever once a
        // clamped 28 becomes the new starting point. Index 2 here MUST be
        // Mar 31, not Mar 28.
        let anchor = TestCalendar.date(2027, 1, 31, calendar: utc)
        let index0 = scheduler.date(forOccurrenceIndex: 0, anchor: anchor, cadence: .monthly, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .monthly, calendar: utc)
        let index2 = scheduler.date(forOccurrenceIndex: 2, anchor: anchor, cadence: .monthly, calendar: utc)

        XCTAssertEqual(index0, TestCalendar.date(2027, 1, 31, calendar: utc))
        XCTAssertEqual(index1, TestCalendar.date(2027, 2, 28, calendar: utc))
        XCTAssertEqual(index2, TestCalendar.date(2027, 3, 31, calendar: utc))
        XCTAssertNotEqual(index2, TestCalendar.date(2027, 3, 28, calendar: utc), "index 2 drifted to Mar 28 -- the anchor's 31st was lost")
    }

    // MARK: - Same shape, but the intervening February is a leap year

    func testMonthlyAnchoredJanuary31_2028_LeapYearFebruary() {
        // Anchor 2028-01-31. 2028 IS a leap year (calendar.isleap(2028) ==
        // True), so:
        //   index 1: Jan 31 + 1 month -> Feb 29 (clamped to the leap day,
        //            not 28)
        //   index 2: Jan 31 + 2 months -> Mar 31
        let anchor = TestCalendar.date(2028, 1, 31, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .monthly, calendar: utc)
        let index2 = scheduler.date(forOccurrenceIndex: 2, anchor: anchor, cadence: .monthly, calendar: utc)

        XCTAssertEqual(index1, TestCalendar.date(2028, 2, 29, calendar: utc))
        XCTAssertEqual(index2, TestCalendar.date(2028, 3, 31, calendar: utc))
    }

    // MARK: - Anchored on the 30th, non-leap February

    func testMonthlyAnchoredJanuary30_2027_ClampsToFebruary28() {
        // Anchor 2027-01-30 (not the 31st, but still past February's last
        // day in a non-leap year): index 1 clamps to Feb 28, the same as
        // the January-31st case, since 30 also exceeds February 2027's
        // 28-day length.
        let anchor = TestCalendar.date(2027, 1, 30, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .monthly, calendar: utc)
        XCTAssertEqual(index1, TestCalendar.date(2027, 2, 28, calendar: utc))
    }

    // MARK: - Anchored on the 15th: no clamping involved, sanity check

    func testMonthlyAnchoredOnTheFifteenth_NoClampingNeeded() {
        // The 15th exists in every month, so this is a plain sanity check
        // with none of the clamping edge cases above.
        let anchor = TestCalendar.date(2027, 5, 15, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .monthly, calendar: utc)
        let index2 = scheduler.date(forOccurrenceIndex: 2, anchor: anchor, cadence: .monthly, calendar: utc)
        XCTAssertEqual(index1, TestCalendar.date(2027, 6, 15, calendar: utc))
        XCTAssertEqual(index2, TestCalendar.date(2027, 7, 15, calendar: utc))
    }

    // MARK: - Yearly anchored on a leap day

    func testYearlyAnchoredOnALeapDay_ClampsToFebruary28InNonLeapYears() {
        // Anchor 2028-02-29 (a leap day; 2028 is a leap year). Yearly
        // occurrence 1 lands in 2029, which is NOT a leap year
        // (calendar.isleap(2029) == False), so Feb 29 clamps to Feb 28.
        //
        // Reasoning, stated explicitly: "add 1 year" to Feb 29 asks
        // Foundation's Gregorian calendar for the 29th of February 2029,
        // which does not exist; Calendar's documented clamping behavior for
        // `date(byAdding:)` returns the last valid day of that month
        // instead of failing, i.e. Feb 28, 2029. This mirrors exactly the
        // monthly clamping behavior verified above, just with a `.year`
        // component instead of `.month`.
        let anchor = TestCalendar.date(2028, 2, 29, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .yearly, calendar: utc)
        XCTAssertEqual(index1, TestCalendar.date(2029, 2, 28, calendar: utc))
    }

    func testYearlyAnchoredOnALeapDay_LandsOnTheLeapDayAgainInTheNextLeapYear() {
        // Anchor 2028-02-29, index 4 -> 2032. 2032 IS a leap year
        // (calendar.isleap(2032) == True), and because every occurrence is
        // computed fresh from the anchor (never from a previously clamped
        // Feb 28), index 4 correctly lands back on Feb 29, not Feb 28.
        let anchor = TestCalendar.date(2028, 2, 29, calendar: utc)
        let index4 = scheduler.date(forOccurrenceIndex: 4, anchor: anchor, cadence: .yearly, calendar: utc)
        XCTAssertEqual(index4, TestCalendar.date(2032, 2, 29, calendar: utc))
    }

    // MARK: - Monthly crossing a year boundary, landing on a leap day

    func testMonthlyAnchoredNovember30_2027_CrossesTheYearBoundaryOntoALeapDay() {
        // Anchor 2027-11-30, index 3: Nov -> Dec -> Jan -> Feb, three
        // months later, landing in February 2028 (a leap year), clamped
        // from day-of-month 30 down to the last day that month actually
        // has, 29.
        let anchor = TestCalendar.date(2027, 11, 30, calendar: utc)
        let index3 = scheduler.date(forOccurrenceIndex: 3, anchor: anchor, cadence: .monthly, calendar: utc)
        XCTAssertEqual(index3, TestCalendar.date(2028, 2, 29, calendar: utc))
    }

    // MARK: - Biweekly across the US spring-forward DST transition

    func testBiweeklyAcrossUSSpringForwardPreservesLocalWallClockTime() {
        // America/Chicago, 2027 spring-forward transition at 2027-03-14
        // 02:00 local (confirmed via zoneinfo; see the class doc comment).
        // Anchor one week before it, 2027-03-07 at 09:00 local, so that
        // occurrence index 1 (14 days later) lands one week AFTER the
        // transition, at 2027-03-21 09:00 local -- crossing the DST jump
        // in between.
        //
        // This specifically discriminates calendar-day arithmetic from
        // fixed-second arithmetic: the anchor's UTC instant is
        // 2027-03-07T15:00:00Z (CST, UTC-6). Adding a fixed 14 * 86,400
        // seconds would land at 2027-03-21T15:00:00Z, which is
        // 2027-03-21 10:00 CDT local -- one hour off, because the
        // intervening spring-forward day was only 23 hours long. Correct
        // calendar-unit addition instead re-derives "14 calendar days
        // later, same local wall clock", landing at 2027-03-21 09:00 CDT
        // local, i.e. 2027-03-21T14:00:00Z.
        let chicago = TestCalendar.chicago
        let anchor = TestCalendar.date(2027, 3, 7, hour: 9, calendar: chicago)
        let expected = TestCalendar.date(2027, 3, 21, hour: 9, calendar: chicago)

        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .biweekly, calendar: chicago)

        XCTAssertEqual(index1, expected)
        // Independently confirm the wall-clock hour really did stay at 9am
        // local (not drift to 10am), reading it back out through the same
        // Chicago calendar.
        let resultHour = index1.map { chicago.component(.hour, from: $0) }
        XCTAssertEqual(resultHour, 9)
    }

    // MARK: - Weekly across a year boundary

    func testWeeklyAcrossTheYearBoundary_LateDecemberIntoJanuary() {
        // Anchor 2027-12-27 (a Monday); +7 days lands on 2028-01-03 (also
        // a Monday), crossing from 2027 into 2028.
        let anchor = TestCalendar.date(2027, 12, 27, calendar: utc)
        let index1 = scheduler.date(forOccurrenceIndex: 1, anchor: anchor, cadence: .weekly, calendar: utc)
        XCTAssertEqual(index1, TestCalendar.date(2028, 1, 3, calendar: utc))
    }

    // MARK: - Anchor integrity over a full year of monthly steps

    func testMonthlyAnchoredJanuary31_SteppedTwelveTimesReturnsToJanuary31NextYear() {
        // Twelve months after Jan 31, 2027 is Jan 31, 2028 -- a full lap
        // back to the same day-of-month the rule was anchored on,
        // regardless of every clamped February in between. This is the
        // clearest possible demonstration that clamping in an intervening
        // month never permanently damages the anchor.
        let anchor = TestCalendar.date(2027, 1, 31, calendar: utc)
        let index12 = scheduler.date(forOccurrenceIndex: 12, anchor: anchor, cadence: .monthly, calendar: utc)
        XCTAssertEqual(index12, TestCalendar.date(2028, 1, 31, calendar: utc))
    }
}
