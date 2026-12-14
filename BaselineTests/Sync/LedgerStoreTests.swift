import PowerSync
import XCTest
@testable import Baseline

/// ``LedgerStore`` against a real in-memory PowerSync database: rows written
/// with SQL must show up in the store's lists, joined, sorted and scoped to
/// one household.
@MainActor
final class LedgerStoreTests: XCTestCase {

    private var database: (any PowerSyncDatabaseProtocol)!
    private var store: LedgerStore!
    private let household = UUID()
    private let otherHousehold = UUID()

    override func setUp() async throws {
        database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        store = LedgerStore(database: database, householdID: household)
    }

    override func tearDown() async throws {
        store.stop()
        try await database.close()
        store = nil
        database = nil
    }

    // MARK: - Helpers

    private func run(_ sql: String, _ parameters: [Sendable?]) async throws {
        try await database.execute(sql: sql, parameters: parameters)
    }

    private func insertAccount(_ id: UUID, name: String, sortIndex: Int, household: UUID? = nil) async throws {
        try await run(
            """
            INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                                  symbol_name, color_hex, sort_index, is_archived)
            VALUES (?, ?, ?, 'card', -500, 'CAD', 'creditcard.fill', '#123456', ?, 0)
            """,
            [id.ledgerText, (household ?? self.household).ledgerText, name, sortIndex]
        )
    }

    private func insertCategory(_ id: UUID, name: String, isSystem: Bool = false) async throws {
        try await run(
            """
            INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index, is_archived)
            VALUES (?, ?, ?, 'expense', 'cart.fill', '#1F6F78', ?, 0, 0)
            """,
            [id.ledgerText, household.ledgerText, name, isSystem ? 1 : 0]
        )
    }

    private func insertTransaction(
        _ id: UUID, amount: Int, date: String, account: UUID? = nil, category: UUID? = nil
    ) async throws {
        try await run(
            """
            INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee,
                                      currency_code, occurrence_key, account_id, category_id)
            VALUES (?, ?, ?, 'expense', ?, 'note', 'payee', 'CAD', '', ?, ?)
            """,
            [id.ledgerText, household.ledgerText, amount, date, account?.ledgerText, category?.ledgerText]
        )
    }

    /// Watch results arrive asynchronously; poll briefly rather than sleep.
    private func eventually(
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("condition not met within 2 seconds", file: file, line: line)
    }

    // MARK: - Tests

    func testAccountsLoadSortedAndScopedToTheHousehold() async throws {
        let first = UUID(), second = UUID()
        try await insertAccount(second, name: "Visa", sortIndex: 2)
        try await insertAccount(first, name: "Wallet", sortIndex: 1)
        try await insertAccount(UUID(), name: "Someone else's", sortIndex: 0, household: otherHousehold)

        store.start()
        await eventually { self.store.accounts.count == 2 }

        XCTAssertEqual(store.accounts.map(\.id), [first, second])
        let visa = store.accounts[1]
        XCTAssertEqual(visa.kind, .card)
        XCTAssertEqual(visa.openingBalance, Money(minorUnits: -500))
        XCTAssertEqual(visa.currencyCode, "CAD")
        XCTAssertFalse(visa.isArchived)
    }

    func testTransactionsCarryNamesAndSortNewestFirstAcrossDateFormats() async throws {
        let account = UUID(), category = UUID()
        try await insertAccount(account, name: "Wallet", sortIndex: 0)
        try await insertCategory(category, name: "Groceries")
        let older = UUID(), newer = UUID()
        // The older one in the app's own format, the newer one as Postgres sends it.
        try await insertTransaction(older, amount: 100, date: "2026-12-07T09:00:00.000Z", account: account, category: category)
        try await insertTransaction(newer, amount: 200, date: "2026-12-07 10:00:00.000000Z")

        store.start()
        await eventually { self.store.transactions.count == 2 }

        XCTAssertEqual(store.transactions.map(\.id), [newer, older])
        let groceries = store.transactions[1]
        XCTAssertEqual(groceries.accountName, "Wallet")
        XCTAssertEqual(groceries.categoryName, "Groceries")
        XCTAssertEqual(groceries.categoryID, category)
        let loose = store.transactions[0]
        XCTAssertNil(loose.accountID)
        XCTAssertEqual(loose.accountName, AccountMapper.unassignedAccountName)
        XCTAssertEqual(loose.categoryName, CategoryMapper.uncategorizedName)
    }

    func testAChangeAfterStartReachesTheStore() async throws {
        store.start()
        await eventually { self.store.categories.isEmpty }

        let id = UUID()
        try await insertCategory(id, name: "Pets")
        await eventually { self.store.categories.map(\.id) == [id] }

        try await run("UPDATE categories SET name = 'Animals' WHERE id = ?", [id.ledgerText])
        await eventually { self.store.categories.first?.name == "Animals" }

        try await run("DELETE FROM categories WHERE id = ?", [id.ledgerText])
        await eventually { self.store.categories.isEmpty }
    }

    func testBudgetsAreAssembledWithTheirLimitsInOrder() async throws {
        let category = UUID(), budget = UUID()
        try await insertCategory(category, name: "Groceries")
        try await run(
            """
            INSERT INTO budgets (id, household_id, name, start_year, start_month, repeats_monthly,
                                 color_hex, is_active, created_at)
            VALUES (?, ?, 'Monthly', 2026, 12, 1, '#0F5257', 1, '2026-12-01T00:00:00.000Z')
            """,
            [budget.ledgerText, household.ledgerText]
        )
        let second = UUID(), first = UUID()
        for (id, sort, categoryID) in [(second, 1, category as UUID?), (first, 0, nil)] {
            try await run(
                """
                INSERT INTO budget_limits (id, household_id, budget_id, category_id, limit_minor_units, sort_index)
                VALUES (?, ?, ?, ?, 40000, ?)
                """,
                [id.ledgerText, household.ledgerText, budget.ledgerText, categoryID?.ledgerText, sort]
            )
        }

        store.start()
        await eventually { self.store.budgets.first?.limits.count == 2 }

        let snapshot = try XCTUnwrap(store.budgets.first)
        XCTAssertEqual(snapshot.startMonth, MonthKey(year: 2026, month: 12))
        XCTAssertNil(snapshot.endMonth)
        XCTAssertTrue(snapshot.repeatsMonthly)
        XCTAssertEqual(snapshot.limits.map(\.id), [first, second])
        XCTAssertEqual(snapshot.limits[1].categoryName, "Groceries")
        XCTAssertEqual(snapshot.limits[0].categoryName, CategoryMapper.uncategorizedName)
    }

    func testRecurringRulesSortBySoonestDueDate() async throws {
        let later = UUID(), sooner = UUID()
        for (id, due) in [(later, "2027-02-01T00:00:00.000Z"), (sooner, "2027-01-01T00:00:00.000Z")] {
            try await run(
                """
                INSERT INTO recurring_rules (id, household_id, name, amount_minor_units, kind, cadence, anchor_date,
                                             occurrence_index, next_due_date, is_active, auto_post, note)
                VALUES (?, ?, 'Rent', 150000, 'expense', 'monthly', '2026-01-01T00:00:00.000Z', 0, ?, 1, 1, '')
                """,
                [id.ledgerText, household.ledgerText, due]
            )
        }

        store.start()
        await eventually { self.store.recurringRules.count == 2 }

        XCTAssertEqual(store.recurringRules.map(\.id), [sooner, later])
        XCTAssertTrue(store.recurringRules[0].autoPost)
        XCTAssertEqual(store.recurringRules[0].cadence, .monthly)
        XCTAssertNotNil(store.nextDueDates[sooner])
    }
}
