import XCTest
@testable import Baseline

/// Every expected value below is hand-derived from `DeepLinkParser`'s
/// documented recognized forms, not copied from the implementation.
final class DeepLinkParserTests: XCTestCase {

    private let parser = DeepLinkParser()

    private func url(_ string: String) throws -> URL {
        try XCTUnwrap(URL(string: string))
    }

    // MARK: - Each valid form

    func testAddTransactionURLParses() throws {
        XCTAssertEqual(parser.parse(try url("baseline://add")), .addTransaction)
    }

    func testInsightsURLParses() throws {
        XCTAssertEqual(parser.parse(try url("baseline://insights")), .insights)
    }

    func testBudgetURLParses() throws {
        let id = UUID()
        XCTAssertEqual(parser.parse(try url("baseline://budget/\(id.uuidString)")), .budget(id))
    }

    func testAccountURLParses() throws {
        let id = UUID()
        XCTAssertEqual(parser.parse(try url("baseline://account/\(id.uuidString)")), .account(id))
    }

    // MARK: - Scheme case-insensitivity

    func testUppercaseSchemeIsAccepted() throws {
        XCTAssertEqual(parser.parse(try url("BASELINE://add")), .addTransaction)
    }

    func testMixedCaseSchemeIsAccepted() throws {
        XCTAssertEqual(parser.parse(try url("BaseLine://insights")), .insights)
    }

    // MARK: - Rejections

    func testWrongSchemeIsRejected() throws {
        XCTAssertNil(parser.parse(try url("other://add")))
    }

    func testUnknownHostIsRejected() throws {
        XCTAssertNil(parser.parse(try url("baseline://unknown")))
    }

    func testMalformedUUIDIsRejected() throws {
        XCTAssertNil(parser.parse(try url("baseline://budget/not-a-uuid")))
    }

    func testMissingUUIDWithNoPathIsRejected() throws {
        XCTAssertNil(parser.parse(try url("baseline://budget")))
    }

    func testMissingUUIDWithTrailingSlashOnlyIsRejected() throws {
        XCTAssertNil(parser.parse(try url("baseline://account/")))
    }

    // MARK: - Trailing path components: rejected

    /// `DeepLinkParser` documents that a deep link names one destination
    /// exactly -- an extra path segment past the id is treated as
    /// malformed, not as ignorable extra context, so this must be `nil`.
    func testTrailingPathComponentAfterUUIDIsRejected() throws {
        let id = UUID()
        XCTAssertNil(parser.parse(try url("baseline://budget/\(id.uuidString)/extra")))
    }

    func testTrailingPathComponentAfterAddIsRejected() throws {
        XCTAssertNil(parser.parse(try url("baseline://add/extra")))
    }

    // MARK: - Query strings do not block parsing

    func testAddURLWithQueryStringStillParses() throws {
        XCTAssertEqual(parser.parse(try url("baseline://add?ref=widget")), .addTransaction)
    }

    func testBudgetURLWithQueryStringStillParses() throws {
        let id = UUID()
        XCTAssertEqual(parser.parse(try url("baseline://budget/\(id.uuidString)?ref=widget")), .budget(id))
    }

    // MARK: - Never crashes on adversarial input

    func testEmptySchemeURLDoesNotCrash() throws {
        XCTAssertNil(parser.parse(try url("baseline:add")))
    }

    func testLowercaseUUIDIsAccepted() throws {
        let id = UUID()
        XCTAssertEqual(
            parser.parse(try url("baseline://account/\(id.uuidString.lowercased())")),
            .account(id)
        )
    }
}
