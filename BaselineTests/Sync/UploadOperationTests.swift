import XCTest
@testable import Baseline

final class UploadOperationTests: XCTestCase {

    func testRefusalsThatNoRetryCanFixArePermanent() {
        XCTAssertTrue(UploadOperation.isPermanent(code: "42501"), "Row Level Security refused the row")
        XCTAssertTrue(UploadOperation.isPermanent(code: "23505"), "unique violation")
        XCTAssertTrue(UploadOperation.isPermanent(code: "23503"), "foreign key violation")
        XCTAssertTrue(UploadOperation.isPermanent(code: "22P02"), "invalid text representation")
    }

    /// Anything else might succeed later, so the change stays queued.
    func testOtherFailuresAreRetried() {
        XCTAssertFalse(UploadOperation.isPermanent(code: nil))
        XCTAssertFalse(UploadOperation.isPermanent(code: "PGRST301"), "expired token")
        XCTAssertFalse(UploadOperation.isPermanent(code: "57014"), "statement timeout")
        XCTAssertFalse(UploadOperation.isPermanent(code: "08006"), "connection failure")
    }
}
