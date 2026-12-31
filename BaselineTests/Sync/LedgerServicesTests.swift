import PowerSync
import XCTest
@testable import Baseline

/// The PowerSync write services against a real in-memory database. Each test
/// checks the rows directly with SQL, so it proves what will be uploaded.
final class LedgerServicesTests: XCTestCase {

    private var database: (any PowerSyncDatabaseProtocol)!
    private var writer: LedgerWriter!
    private let household = UUID()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    override func setUp() async throws {
        database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        writer = LedgerWriter(database: database, householdID: household)
    }

    override func tearDown() async throws {
        try await database.close()
        database = nil
        writer = nil
    }

    // MARK: - Helpers

    private func count(_ sql: String, _ parameters: [Sendable?] = []) async throws -> Int {
        try await database.get(sql: sql, parameters: parameters) { row in try row.getInt(index: 0) }
    }

    private func text(_ sql: String, _ parameters: [Sendable?]) async throws -> String? {
        try await database.get(sql: sql, parameters: parameters) { row in row.getStringOptional(index: 0) }
    }

    private func makeAccount(_ name: String = "Wallet", currency: String = "CAD") async throws -> UUID {
        try await AccountService(writer: writer).create(
            AccountDraft(name: name, kind: .cash, currencyCode: currency, symbolName: "banknote.fill", colorHex: "#0F5257")
        )
    }

    private func makeCategory(_ name: String = "Groceries", isSystem: Bool = false) async throws -> UUID {
        if isSystem {
            let id = UUID()
            try await database.execute(
                sql: """
                    INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index, is_archived)
                    VALUES (?, ?, 'Uncategorized', 'both', 'tag.fill', '#5C6B6E', 1, 900, 0)
                    """,
                parameters: [id.ledgerText, household.ledgerText]
            )
            return id
        }
        return try await CategoryService(writer: writer).create(
            CategoryDraft(name: name, kind: .expense, symbolName: "cart.fill", colorHex: "#1F6F78")
        )
    }

    /// The validator requires both an account and a category.
    private func makeTransaction(account: UUID, category: UUID, amount: Int = 1_250) async throws -> UUID {
        try await TransactionService(writer: writer).create(
            TransactionDraft(amount: Money(minorUnits: amount), kind: .expense, date: Date(),
                             accountID: account, categoryID: category)
        )
    }

    private func assertThrowsServiceError(
        _ expected: String,
        _ body: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await body()
            XCTFail("expected ServiceError.\(expected)", file: file, line: line)
        } catch let error as ServiceError {
            XCTAssertTrue(String(describing: error).hasPrefix(expected), "got \(error)", file: file, line: line)
        } catch {
            XCTFail("expected ServiceError.\(expected), got \(error)", file: file, line: line)
        }
    }

    // MARK: - Transactions

    func testATransactionTakesItsAccountsCurrencyAndIsQueuedForUpload() async throws {
        let account = try await makeAccount(currency: "CAD")
        let id = try await makeTransaction(account: account, category: try await makeCategory())

        let currency = try await text("SELECT currency_code FROM transactions WHERE id = ?", [id.ledgerText])
        XCTAssertEqual(currency, "CAD")
        let household = try await text("SELECT household_id FROM transactions WHERE id = ?", [id.ledgerText])
        XCTAssertEqual(household, self.household.ledgerText)
        let queued = try await count("SELECT count(*) FROM ps_crud")
        XCTAssertGreaterThanOrEqual(queued, 2, "the account and the transaction both wait for upload")
    }

    func testAnInvalidDraftWritesNothing() async throws {
        await assertThrowsServiceError("validationFailed") {
            _ = try await TransactionService(writer: self.writer).create(
                TransactionDraft(amount: .zero, kind: .expense, date: Date())
            )
        }
        let rows = try await count("SELECT count(*) FROM transactions")
        XCTAssertEqual(rows, 0)
    }

    /// The error has to come out of PowerSync's transaction unchanged, or the
    /// screens would show "couldn't save" instead of the real reason.
    func testUpdatingAMissingTransactionReportsNotFound() async throws {
        await assertThrowsServiceError("notFound") {
            try await TransactionService(writer: self.writer).update(
                UUID(), with: TransactionDraft(amount: Money(minorUnits: 100), kind: .expense, date: Date(),
                                               accountID: UUID(), categoryID: UUID())
            )
        }
    }

    func testAReferenceToAnotherHouseholdsAccountIsRefused() async throws {
        let foreign = try await AccountService(writer: LedgerWriter(database: database, householdID: UUID()))
            .create(AccountDraft(name: "Theirs", kind: .cash, currencyCode: "USD",
                                 symbolName: "banknote.fill", colorHex: "#0F5257"))
        let category = try await makeCategory()
        await assertThrowsServiceError("notFound") {
            _ = try await self.makeTransaction(account: foreign, category: category)
        }
    }

    // MARK: - Accounts

    func testDeletingAnAccountCanMoveItsTransactionsAndTheirCurrency() async throws {
        let wallet = try await makeAccount("Wallet", currency: "CAD")
        let card = try await makeAccount("Card", currency: "USD")
        let entry = try await makeTransaction(account: wallet, category: try await makeCategory())

        try await AccountService(writer: writer).delete(wallet, strategy: .reassign(to: card))

        let moved = try await text("SELECT account_id || '/' || currency_code FROM transactions WHERE id = ?", [entry.ledgerText])
        XCTAssertEqual(moved, "\(card.ledgerText)/USD")
        let accounts = try await count("SELECT count(*) FROM accounts")
        XCTAssertEqual(accounts, 1)
    }

    func testDeletingAnAccountCanDeleteItsTransactions() async throws {
        let wallet = try await makeAccount()
        let card = try await makeAccount("Card")
        let category = try await makeCategory()
        _ = try await makeTransaction(account: wallet, category: category)
        let survivor = try await makeTransaction(account: card, category: category)

        try await AccountService(writer: writer).delete(wallet, strategy: .deleteTransactions)

        let remaining = try await text("SELECT group_concat(id) FROM transactions", [])
        XCTAssertEqual(remaining, survivor.ledgerText, "only the other account's entry survives")
    }

    func testAnAccountCannotBeReassignedToItself() async throws {
        let wallet = try await makeAccount()
        await assertThrowsServiceError("refused") {
            try await AccountService(writer: self.writer).delete(wallet, strategy: .reassign(to: wallet))
        }
        let accounts = try await count("SELECT count(*) FROM accounts")
        XCTAssertEqual(accounts, 1)
    }

    // MARK: - Categories

    func testTheBuiltInCategoryCannotBeDeleted() async throws {
        let system = try await makeCategory(isSystem: true)
        await assertThrowsServiceError("refused") {
            try await CategoryService(writer: self.writer).delete(system, reassigningTo: nil)
        }
    }

    func testDeletingACategoryMovesEntriesToUncategorizedAndDropsItsLimits() async throws {
        let system = try await makeCategory(isSystem: true)
        let groceries = try await makeCategory("Groceries")
        let entry = try await makeTransaction(account: try await makeAccount(), category: groceries)
        let budgets = BudgetService(writer: writer)
        let budget = try await budgets.create(monthlyBudget(limiting: groceries))
        try await budgets.setLimit(budgetID: budget, categoryID: groceries, limit: Money(minorUnits: 40_000))

        try await CategoryService(writer: writer).delete(groceries, reassigningTo: nil)

        let category = try await text("SELECT category_id FROM transactions WHERE id = ?", [entry.ledgerText])
        XCTAssertEqual(category, system.ledgerText)
        let limits = try await count("SELECT count(*) FROM budget_limits")
        XCTAssertEqual(limits, 0)
    }

    // MARK: - Budgets

    /// The validator requires at least one limit. The service stores the budget
    /// only; the editor then sets each limit, as the tests do.
    private func monthlyBudget(limiting category: UUID) -> BudgetDraft {
        BudgetDraft(name: "Monthly", startMonth: MonthKey(year: 2026, month: 12), colorHex: "#0F5257",
                    limits: [BudgetLimitDraft(categoryID: category, limit: Money(minorUnits: 40_000))])
    }

    func testSettingALimitTwiceUpdatesRatherThanDuplicates() async throws {
        let groceries = try await makeCategory()
        let budgets = BudgetService(writer: writer)
        let budget = try await budgets.create(monthlyBudget(limiting: groceries))

        try await budgets.setLimit(budgetID: budget, categoryID: groceries, limit: Money(minorUnits: 40_000))
        try await budgets.setLimit(budgetID: budget, categoryID: groceries, limit: Money(minorUnits: 50_000))

        let limits = try await count("SELECT count(*) FROM budget_limits")
        XCTAssertEqual(limits, 1)
        let amount = try await count("SELECT limit_minor_units FROM budget_limits")
        XCTAssertEqual(amount, 50_000)

        try await budgets.delete(budget)
        let afterDelete = try await count("SELECT count(*) FROM budget_limits")
        XCTAssertEqual(afterDelete, 0, "the local copy has no cascade, so the service removes limits itself")
    }

    // MARK: - Recurring

    private func makeRule(autoPost: Bool = true, account: UUID? = nil) async throws -> UUID {
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        return try await RecurringService(writer: writer).create(
            RecurringRuleDraft(name: "Rent", amount: Money(minorUnits: 150_000), kind: .expense,
                               cadence: .monthly, anchorDate: anchor, autoPost: autoPost),
            accountID: account, categoryID: nil, calendar: calendar
        )
    }

    func testPostingIsIdempotentAndAdvancesTheRule() async throws {
        let account = try await makeAccount(currency: "CAD")
        let rule = try await makeRule(account: account)
        let asOf = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let service = RecurringService(writer: writer)

        let first = try await service.postDueOccurrences(asOf: asOf, calendar: calendar)
        XCTAssertEqual(first, 4, "September through December")
        let second = try await service.postDueOccurrences(asOf: asOf, calendar: calendar)
        XCTAssertEqual(second, 0)

        let index = try await count("SELECT occurrence_index FROM recurring_rules WHERE id = ?", [rule.ledgerText])
        XCTAssertEqual(index, 4)
        let posted = try await count(
            "SELECT count(*) FROM transactions WHERE origin_rule_id = ? AND currency_code = 'CAD' AND payee = 'Rent'",
            [rule.ledgerText]
        )
        XCTAssertEqual(posted, 4)
    }

    /// Two phones posting the same occurrence offline must upload one row.
    func testPostedTransactionIdsAreDerivedFromHouseholdAndOccurrence() async throws {
        let rule = try await makeRule()
        let asOf = calendar.date(from: DateComponents(year: 2026, month: 9, day: 2))!
        _ = try await RecurringService(writer: writer).postDueOccurrences(asOf: asOf, calendar: calendar)

        let key = "\(rule.uuidString)#0"
        let stored = try await text("SELECT id FROM transactions WHERE occurrence_key = ?", [key])
        let expected = LedgerIDs.postedOccurrence(household: household, occurrenceKey: key)
        XCTAssertEqual(stored, expected.ledgerText)
        XCTAssertEqual(expected, LedgerIDs.postedOccurrence(household: household, occurrenceKey: key))
        XCTAssertNotEqual(expected, LedgerIDs.postedOccurrence(household: UUID(), occurrenceKey: key))
        XCTAssertEqual(Array(expected.ledgerText)[14], "5", "a version 5 UUID")
    }

    func testRulesThatDoNotAutoPostAreLeftForTheUser() async throws {
        _ = try await makeRule(autoPost: false)
        let asOf = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let posted = try await RecurringService(writer: writer).postDueOccurrences(asOf: asOf, calendar: calendar)
        XCTAssertEqual(posted, 0)
    }

    // MARK: - Envelopes

    private func envelopeAmounts(_ category: UUID) async throws -> [Int] {
        try await database.getAll(
            sql: "SELECT amount_minor_units FROM envelope_entries WHERE category_id = ? ORDER BY amount_minor_units",
            parameters: [category.ledgerText]
        ) { row in try row.getInt(index: 0) }
    }

    func testSettingAmountsWritesStartsForTheDayAndReadsBack() async throws {
        let groceries = try await makeCategory("Groceries")
        let fun = try await makeCategory("Fun")
        try await EnvelopeService(writer: writer).setAmounts(
            [(groceries, 45_000), (fun, -2_500)], asOf: "2026-12-24"
        )
        let groceriesAmounts = try await envelopeAmounts(groceries)
        let funAmounts = try await envelopeAmounts(fun)
        XCTAssertEqual(groceriesAmounts, [45_000])
        XCTAssertEqual(funAmounts, [-2_500])
        let entries = try await database.getAll(
            sql: LedgerQueries.envelopeEntriesSQL, parameters: [household.ledgerText], mapper: LedgerQueries.envelopeEntry
        )
        XCTAssertEqual(Set(entries.map(\.kind)), [.start])
        XCTAssertEqual(Set(entries.compactMap(\.asOf)), ["2026-12-24"])
    }

    func testAMoveIsTwoHalvesAndUndoRemovesBoth() async throws {
        let groceries = try await makeCategory("Groceries")
        let fun = try await makeCategory("Fun")
        let service = EnvelopeService(writer: writer)
        try await service.move(3_000, from: groceries, to: fun)
        let groceriesAmounts = try await envelopeAmounts(groceries)
        let funAmounts = try await envelopeAmounts(fun)
        XCTAssertEqual(groceriesAmounts, [-3_000])
        XCTAssertEqual(funAmounts, [3_000])

        let entries = try await database.getAll(
            sql: LedgerQueries.envelopeEntriesSQL, parameters: [household.ledgerText], mapper: LedgerQueries.envelopeEntry
        )
        try await service.undo(try XCTUnwrap(entries.first))
        let left = try await count("SELECT count(*) FROM envelope_entries")
        XCTAssertEqual(left, 0)
    }

    func testEnvelopeChangesAreRefusedWhenTheyMakeNoSense() async throws {
        let groceries = try await makeCategory("Groceries")
        let service = EnvelopeService(writer: writer)
        await assertThrowsServiceError("refused") { try await service.adjust(groceries, by: 0) }
        await assertThrowsServiceError("refused") { try await service.move(100, from: groceries, to: groceries) }
        await assertThrowsServiceError("refused") { try await service.adjust(groceries, by: 100_000_000_000) }
        await assertThrowsServiceError("notFound") { try await service.adjust(UUID(), by: 100) }
        let rows = try await count("SELECT count(*) FROM envelope_entries")
        XCTAssertEqual(rows, 0)
    }

    // MARK: - Reconciling

    func testLinesCanBeMarkedReconciledOrNot() async throws {
        let account = try await makeAccount()
        let category = try await makeCategory()
        let first = try await makeTransaction(account: account, category: category)
        let second = try await makeTransaction(account: account, category: category)
        let service = TransactionService(writer: writer)

        let manual = try await count("SELECT count(*) FROM transactions WHERE is_reconciled = 1")
        XCTAssertEqual(manual, 2, "manual entries are reconciled at once")

        try await service.setReconciled([first, second], false)
        let unreconciled = try await count("SELECT count(*) FROM transactions WHERE is_reconciled = 0")
        XCTAssertEqual(unreconciled, 2)

        try await service.setReconciled([first], true)
        let rows = try await database.getAll(
            sql: LedgerQueries.transactionsSQL, parameters: [household.ledgerText], mapper: LedgerQueries.transaction
        )
        XCTAssertEqual(rows.first { $0.id == first }?.isReconciled, true)
        XCTAssertEqual(rows.first { $0.id == second }?.isReconciled, false)
    }
}
