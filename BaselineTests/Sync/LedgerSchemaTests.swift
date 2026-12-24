import PowerSync
import XCTest
@testable import Baseline

/// Proves the local PowerSync database opens with ``LedgerSchema`` and that a
/// local write is queued for upload. Runs entirely offline, in memory.
final class LedgerSchemaTests: XCTestCase {

    private var database: (any PowerSyncDatabaseProtocol)!

    override func setUp() async throws {
        database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
    }

    override func tearDown() async throws {
        try await database.close()
        database = nil
    }

    func testSchemaIsValid() throws {
        XCTAssertNoThrow(try LedgerSchema.schema.validate())
    }

    func testEveryServerTableHasALocalTablePlusTheRejectionLog() {
        let names = Set(LedgerSchema.schema.tables.map(\.name))
        XCTAssertEqual(names, [
            "households", "accounts", "categories", "recurring_rules",
            "transactions", "budgets", "budget_limits", "import_profiles", "envelope_entries",
            "upload_rejections",
        ])
    }

    func testALocalInsertReadsBackAndIsQueuedForUpload() async throws {
        let id = UUID().uuidString.lowercased()
        try await database.execute(
            sql: """
                INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee, currency_code, occurrence_key)
                VALUES (?, ?, ?, ?, ?, '', '', 'USD', '')
                """,
            parameters: [id, UUID().uuidString.lowercased(), 1250, "expense", LedgerDateCoding.string(from: Date())]
        )

        let amount = try await database.get(
            sql: "SELECT amount_minor_units FROM transactions WHERE id = ?",
            parameters: [id]
        ) { cursor in try cursor.getInt64(index: 0) }
        XCTAssertEqual(amount, 1250)

        let pending = try await database.getNextCrudTransaction()
        let entry = try XCTUnwrap(pending?.crud.first)
        XCTAssertEqual(entry.table, "transactions")
        XCTAssertEqual(entry.id, id)
        XCTAssertEqual(entry.op, .put)
    }
}
