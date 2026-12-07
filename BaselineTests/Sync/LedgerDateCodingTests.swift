import XCTest
@testable import Baseline

final class LedgerDateCodingTests: XCTestCase {

    private let reference = Date(timeIntervalSince1970: 1_796_655_845.125) // 2026-12-07T15:04:05.125Z, exact in binary

    func testWritesUTCWithMilliseconds() {
        XCTAssertEqual(LedgerDateCoding.string(from: reference), "2026-12-07T15:04:05.125Z")
    }

    func testRoundTrips() throws {
        let text = LedgerDateCoding.string(from: reference)
        let parsed = try XCTUnwrap(LedgerDateCoding.date(from: text))
        XCTAssertEqual(parsed.timeIntervalSince1970, reference.timeIntervalSince1970, accuracy: 0.001)
    }

    /// What PowerSync streams down from a Postgres `timestamptz`.
    func testReadsPostgresStyleWithSpaceAndMicroseconds() throws {
        let parsed = try XCTUnwrap(LedgerDateCoding.date(from: "2026-12-07 15:04:05.125432Z"))
        XCTAssertEqual(parsed.timeIntervalSince1970, reference.timeIntervalSince1970, accuracy: 0.001)
    }

    func testReadsWithoutFractionAndWithNumericOffset() throws {
        let utc = try XCTUnwrap(LedgerDateCoding.date(from: "2026-12-07 15:04:05+00"))
        XCTAssertEqual(utc.timeIntervalSince1970, 1_796_655_845, accuracy: 0.001)

        let offset = try XCTUnwrap(LedgerDateCoding.date(from: "2026-12-07T10:04:05-05:00"))
        XCTAssertEqual(offset.timeIntervalSince1970, 1_796_655_845, accuracy: 0.001)
    }

    func testRejectsTextThatIsNotATimestamp() {
        XCTAssertNil(LedgerDateCoding.date(from: ""))
        XCTAssertNil(LedgerDateCoding.date(from: "yesterday"))
        XCTAssertNil(LedgerDateCoding.date(from: "2026-13-45T99:00:00Z"))
    }
}
