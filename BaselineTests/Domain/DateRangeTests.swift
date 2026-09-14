import XCTest
@testable import Baseline

/// Pins the half-open (`start <= d < end`) contract of `DateRange` itself,
/// independent of any calendar or scope. See `DateRange`'s doc comment for
/// why half-open is the correct choice for this app.
final class DateRangeTests: XCTestCase {
    private let calendar = TestCalendar.utc

    private var start: Date { TestCalendar.date(2027, 3, 1, calendar: calendar) }
    private var end: Date { TestCalendar.date(2027, 4, 1, calendar: calendar) }

    // MARK: - Inclusive at start, exclusive at end

    func testContainsIsInclusiveAtStart() {
        let range = DateRange(start: start, end: end)
        XCTAssertTrue(range.contains(start))
    }

    func testContainsIsExclusiveAtEnd() {
        // This is the defining half-open property: a date exactly equal to
        // `end` must NOT be considered inside the range.
        let range = DateRange(start: start, end: end)
        XCTAssertFalse(range.contains(end))
    }

    func testContainsADateStrictlyInside() {
        let range = DateRange(start: start, end: end)
        let midMonth = TestCalendar.date(2027, 3, 15, calendar: calendar)
        XCTAssertTrue(range.contains(midMonth))
    }

    func testDoesNotContainADateBeforeStart() {
        let range = DateRange(start: start, end: end)
        let beforeStart = TestCalendar.date(2027, 2, 28, calendar: calendar)
        XCTAssertFalse(range.contains(beforeStart))
    }

    func testDoesNotContainADateAfterEnd() {
        let range = DateRange(start: start, end: end)
        let afterEnd = TestCalendar.date(2027, 4, 15, calendar: calendar)
        XCTAssertFalse(range.contains(afterEnd))
    }

    // MARK: - Zero-width range

    func testZeroWidthRangeContainsNothingIncludingItsOwnBoundary() {
        let instant = TestCalendar.date(2027, 3, 1, hour: 12, calendar: calendar)
        let zeroWidth = DateRange(start: instant, end: instant)
        XCTAssertFalse(zeroWidth.contains(instant))
    }

    // MARK: - Adjacent ranges tile without overlap

    func testAdjacentRangesShareABoundaryButDoNotOverlap() {
        // March's end instant is exactly April's start instant. Half-open
        // semantics mean that shared instant belongs to April, not March.
        let march = DateRange(start: start, end: end)
        let april = DateRange(start: end, end: TestCalendar.date(2027, 5, 1, calendar: calendar))

        XCTAssertEqual(march.end, april.start)
        XCTAssertFalse(march.contains(end))
        XCTAssertTrue(april.contains(end))
    }

    func testABoundaryDateBelongsToExactlyOneOfTwoAdjacentRanges() {
        let march = DateRange(start: start, end: end)
        let april = DateRange(start: end, end: TestCalendar.date(2027, 5, 1, calendar: calendar))
        let boundary = end

        let belongsToMarch = march.contains(boundary)
        let belongsToApril = april.contains(boundary)

        // Exactly one of the two must be true -- never both, never neither.
        XCTAssertNotEqual(belongsToMarch, belongsToApril)
    }

    // MARK: - Equatable

    func testEqualStartAndEndAreEqual() {
        XCTAssertEqual(DateRange(start: start, end: end), DateRange(start: start, end: end))
    }

    func testDifferentEndIsNotEqual() {
        let other = TestCalendar.date(2027, 4, 2, calendar: calendar)
        XCTAssertNotEqual(DateRange(start: start, end: end), DateRange(start: start, end: other))
    }
}
