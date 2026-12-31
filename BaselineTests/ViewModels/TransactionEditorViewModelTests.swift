import PowerSync
import XCTest
@testable import Baseline

/// Behavioural tests for ``TransactionEditorViewModel``.
///
/// The repositories are hand-built arrays — the view model only reads
/// `unarchived()`, so "an archived category" or "a repository that fails" is a
/// one-line scenario. `TransactionService` is the **real** one on an in-memory
/// PowerSync database: the point of the save tests is that the draft this type
/// assembles is one the service actually accepts, which a stub could not show.
///
/// Every expectation is hand-derived — amounts as the minor-unit count those keys
/// produce (`1 2 5 0` → 1250 → $12.50), dates as fixed literals, `now` injected —
/// so nothing here depends on when it runs.
@MainActor
final class TransactionEditorViewModelTests: XCTestCase {

    // MARK: - Fixture identifiers

    private let accountID = UUID()
    private let cardAccountID = UUID()
    private let groceriesID = UUID()
    private let salaryID = UUID()
    private let transfersID = UUID()
    private let archivedID = UUID()

    /// The instant every view model under test is opened at: 14 March 2025, 09:00
    /// UTC. Well inside the validator's date window in both directions.
    private let referenceNow = TestCalendar.date(2025, 3, 14, hour: 9)

    // MARK: - Fresh draft

    func testFreshDraftIsInvalidBecauseTheAmountIsZero() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel

        XCTAssertEqual(viewModel.draft.amount, Money.zero)
        XCTAssertEqual(viewModel.draft.kind, .expense)
        XCTAssertEqual(viewModel.intent, .create)
        XCTAssertFalse(viewModel.canSave)
        XCTAssertTrue(viewModel.validationErrors.contains(.nonPositiveAmount))
        XCTAssertNil(
            viewModel.amountErrorMessage,
            "an untouched form must not accuse the user of anything yet"
        )
    }

    // MARK: - Amount

    func testTheAmountIsReadAsWritten() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel

        viewModel.amountText = "755"
        XCTAssertEqual(viewModel.draft.amount, Money(minorUnits: 75_500))

        viewModel.amountText = "12.50"
        XCTAssertEqual(viewModel.draft.amount, Money(minorUnits: 1_250))
    }

    func testClearingTheAmountMakesItZeroAndUntouched() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel

        viewModel.amountText = "12.50"
        viewModel.amountText = ""

        XCTAssertEqual(viewModel.draft.amount, Money.zero)
        XCTAssertTrue(viewModel.isPristine)
    }

    // MARK: - canSave

    func testCanSaveBecomesTrueOnceAmountAccountAndCategoryAreChosen() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()

        viewModel.amountText = "0.99"
        XCTAssertFalse(viewModel.canSave, "an amount alone is not a transaction")

        viewModel.select(accountID: accountID)
        XCTAssertFalse(viewModel.canSave)

        viewModel.select(categoryID: groceriesID)

        XCTAssertTrue(viewModel.canSave)
        XCTAssertEqual(viewModel.validationErrors, [])
        XCTAssertEqual(viewModel.draft.amount, Money(minorUnits: 99))
    }

    func testMissingAccountAndCategoryBothSurfaceAsFieldMessages() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()

        viewModel.amountText = "0.05"

        XCTAssertEqual(viewModel.accountErrorMessage, ValidationError.missingAccount.message)
        XCTAssertEqual(viewModel.categoryErrorMessage, ValidationError.missingCategory.message)
        XCTAssertTrue(viewModel.validationErrors.contains(.missingAccount))
        XCTAssertTrue(viewModel.validationErrors.contains(.missingCategory))
        XCTAssertNil(viewModel.amountErrorMessage, "five cents is a positive amount")
    }

    // MARK: - The category/kind invariant

    func testChangingKindToIncomeKeepsASpendingCategoryAsARefund() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()
        viewModel.select(categoryID: groceriesID)

        viewModel.kind = .income

        XCTAssertEqual(viewModel.draft.categoryID, groceriesID, "money in on a spending category is a refund")
        XCTAssertFalse(viewModel.validationErrors.contains(.categoryKindMismatch))
        XCTAssertEqual(
            viewModel.selectableCategories.map { $0.id },
            [groceriesID, transfersID, salaryID],
            "income may be tagged by every unarchived category, in sort order"
        )
    }

    func testChangingKindToExpenseClearsAnIncomeOnlyCategory() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()
        viewModel.kind = .income
        viewModel.select(categoryID: salaryID)

        viewModel.kind = .expense

        XCTAssertNil(viewModel.draft.categoryID, "an income-only category must not survive a flip to expense")
    }

    func testCategoryThatAllowsBothDirectionsSurvivesAKindChange() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()
        viewModel.select(categoryID: transfersID)

        viewModel.kind = .income

        XCTAssertEqual(viewModel.draft.categoryID, transfersID)
        XCTAssertFalse(viewModel.validationErrors.contains(.categoryKindMismatch))
    }

    func testSelectableCategoriesExcludeArchivedAndWrongDirectionEntries() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()

        let selectable = viewModel.selectableCategories.map { $0.id }

        XCTAssertEqual(selectable, [groceriesID, transfersID])
        XCTAssertFalse(selectable.contains(archivedID), "archived categories are never offered")
        XCTAssertFalse(selectable.contains(salaryID), "an income category cannot tag an expense")
    }

    // MARK: - Editing an existing entry

    func testEditingAnExistingSnapshotPrePopulatesTheDraft() async throws {
        let existing = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 4_285),
            kind: .expense,
            date: TestCalendar.date(2025, 3, 10),
            note: "weekly shop",
            payee: "Corner Market",
            accountID: accountID,
            categoryID: groceriesID
        )
        let fixture = try await makeFixture(existing: existing)
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()

        XCTAssertEqual(viewModel.intent, .edit(existing.id))
        XCTAssertTrue(viewModel.isEditingExistingEntry)
        XCTAssertEqual(viewModel.title, "Edit entry")
        XCTAssertEqual(viewModel.draft.amount, Money(minorUnits: 4_285))
        XCTAssertEqual(viewModel.draft.kind, .expense)
        XCTAssertEqual(viewModel.draft.date, TestCalendar.date(2025, 3, 10))
        XCTAssertEqual(viewModel.draft.payee, "Corner Market")
        XCTAssertEqual(viewModel.draft.note, "weekly shop")
        XCTAssertEqual(viewModel.draft.accountID, accountID)
        XCTAssertEqual(viewModel.draft.categoryID, groceriesID)
        XCTAssertTrue(viewModel.canSave)

        // The field is seeded with the amount as it would have been typed, so
        // backspacing it behaves like backspacing one just typed.
        XCTAssertEqual(viewModel.amountText, "42.85")
        viewModel.amountText = "42.8"
        XCTAssertEqual(viewModel.draft.amount, Money(minorUnits: 4_280))
    }

    // MARK: - Saving

    func testSaveCreatesTheTransactionAndReportsSuccess() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()

        viewModel.amountText = "42.85"
        viewModel.select(accountID: accountID)
        viewModel.select(categoryID: groceriesID)
        viewModel.payee = "Corner Market"

        let saved = await viewModel.save()
        XCTAssertTrue(saved)
        XCTAssertNil(viewModel.errorMessage)

        let stored = try await fixture.storedTransactions()
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.amount, Money(minorUnits: 4_285))
        XCTAssertEqual(stored.first?.kind, .expense)
        XCTAssertEqual(stored.first?.payee, "Corner Market")
        XCTAssertEqual(stored.first?.accountID, accountID)
        XCTAssertEqual(stored.first?.categoryID, groceriesID)
    }

    func testSaveRefusesAnInvalidDraftAndWritesNothing() async throws {
        let fixture = try await makeFixture()
        let viewModel = fixture.viewModel
        viewModel.loadReferenceData()
        viewModel.amountText = "0.07"

        let refused = await viewModel.save()
        XCTAssertFalse(refused)
        XCTAssertEqual(
            viewModel.errorMessage,
            ServiceError.validationFailed([.missingAccount]).message,
            "the banner gets the generic validation sentence; the fields carry the specifics"
        )
        let stored = try await fixture.storedTransactions()
        XCTAssertTrue(stored.isEmpty, "a refused save must leave no partial record behind")
    }

    func testSaveAppliesAnEditToTheExistingRecordRatherThanAddingOne() async throws {
        let fixture = try await makeFixture()
        let createdID = try await fixture.transactionService.create(
            TransactionDraft(
                amount: Money(minorUnits: 1_000),
                kind: .expense,
                date: referenceNow,
                payee: "Bakery",
                accountID: accountID,
                categoryID: groceriesID
            ),
            now: referenceNow
        )

        let found = try await fixture.storedTransactions().first { $0.id == createdID }
        let saved = try XCTUnwrap(found)
        let editor = makeViewModel(existing: saved, fixture: fixture)
        editor.loadReferenceData()
        editor.amountText = "100.05"

        let edited = await editor.save()
        XCTAssertTrue(edited)

        let stored = try await fixture.storedTransactions()
        XCTAssertEqual(stored.count, 1, "an edit must not create a second row")
        XCTAssertEqual(stored.first?.amount, Money(minorUnits: 10_005))
        XCTAssertEqual(stored.first?.id, createdID)
    }

    // MARK: - Failure reporting

    func testAFailingRepositoryIsReportedRatherThanSwallowed() async throws {
        let failure = ServiceError.fetchFailed(operation: "test", underlying: TestFailure.expected)
        let fixture = try await makeFixture(categoryError: failure)
        let viewModel = fixture.viewModel

        viewModel.loadReferenceData()

        XCTAssertEqual(viewModel.errorMessage, failure.message)
        XCTAssertTrue(viewModel.selectableCategories.isEmpty)

        viewModel.dismissError()
        XCTAssertNil(viewModel.errorMessage)
    }

    // MARK: - Fixture

    /// Everything one test needs.
    private struct Fixture {
        let database: any PowerSyncDatabaseProtocol
        let household: UUID
        let transactionService: TransactionService
        let accounts: FakeAccountRepository
        let categories: FakeCategoryRepository
        let viewModel: TransactionEditorViewModel

        /// What the database now holds, newest first, read the way the app reads it.
        func storedTransactions() async throws -> [TransactionSnapshot] {
            try await database.getAll(
                sql: LedgerQueries.transactionsSQL,
                parameters: [household.ledgerText],
                mapper: LedgerQueries.transaction
            ).sorted { $0.date > $1.date }
        }
    }

    /// Builds an in-memory ledger holding two accounts and four categories, the
    /// matching repository doubles, and a view model wired to all of it.
    ///
    /// The rows are inserted as well as the snapshots because
    /// `TransactionService` resolves `draft.accountID` / `draft.categoryID` against
    /// the database and throws `notFound` for an id it cannot see, so a save test
    /// needs both halves to agree.
    private func makeFixture(
        existing: TransactionSnapshot? = nil,
        categoryError: Error? = nil
    ) async throws -> Fixture {
        let database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        let household = UUID()
        addTeardownBlock { try? await database.close() }

        let accountSnapshots = [
            SnapshotFixtures.makeAccount(id: accountID, name: "Everyday", kind: .cash, sortIndex: 0),
            SnapshotFixtures.makeAccount(id: cardAccountID, name: "Visa", kind: .card, sortIndex: 1)
        ]
        let categorySnapshots = [
            SnapshotFixtures.makeCategory(id: groceriesID, name: "Groceries", kind: .expense, sortIndex: 0),
            SnapshotFixtures.makeCategory(id: transfersID, name: "Transfers", kind: .both, sortIndex: 1),
            SnapshotFixtures.makeCategory(id: salaryID, name: "Salary", kind: .income, sortIndex: 2),
            SnapshotFixtures.makeCategory(id: archivedID, name: "Old habit", kind: .expense, sortIndex: 3, isArchived: true)
        ]

        for account in accountSnapshots {
            try await database.execute(
                sql: """
                    INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                                          symbol_name, color_hex, sort_index, is_archived)
                    VALUES (?, ?, ?, ?, 0, ?, 'banknote.fill', '#0F5257', ?, 0)
                    """,
                parameters: [account.id.ledgerText, household.ledgerText, account.name, account.kind.rawValue,
                             account.currencyCode, account.sortIndex]
            )
        }
        for category in categorySnapshots {
            try await database.execute(
                sql: """
                    INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system,
                                            sort_index, is_archived)
                    VALUES (?, ?, ?, ?, 'cart.fill', '#1F6F78', 0, ?, ?)
                    """,
                parameters: [category.id.ledgerText, household.ledgerText, category.name, category.kind.rawValue,
                             category.sortIndex, category.isArchived ? 1 : 0]
            )
        }

        let accounts = FakeAccountRepository(snapshots: accountSnapshots)
        let categories = FakeCategoryRepository(snapshots: categorySnapshots, error: categoryError)
        let service = TransactionService(writer: LedgerWriter(database: database, householdID: household))

        return Fixture(
            database: database,
            household: household,
            transactionService: service,
            accounts: accounts,
            categories: categories,
            viewModel: TransactionEditorViewModel(
                existing: existing,
                transactionService: service,
                accounts: accounts,
                categories: categories,
                now: referenceNow,
                calendar: TestCalendar.utc
            )
        )
    }

    /// A second view model over an existing fixture, for the edit-after-create
    /// test.
    private func makeViewModel(
        existing: TransactionSnapshot,
        fixture: Fixture
    ) -> TransactionEditorViewModel {
        TransactionEditorViewModel(
            existing: existing,
            transactionService: fixture.transactionService,
            accounts: fixture.accounts,
            categories: fixture.categories,
            now: referenceNow,
            calendar: TestCalendar.utc
        )
    }
}

/// A stand-in underlying error, so a wrapped `ServiceError` can be built without
/// borrowing an unrelated real one.
private enum TestFailure: Error {
    case expected
}

/// Array-backed ``AccountRepository``, optionally failing.
@MainActor
private final class FakeAccountRepository: AccountRepository {
    private let snapshots: [AccountSnapshot]
    private let error: Error?

    init(snapshots: [AccountSnapshot], error: Error? = nil) {
        self.snapshots = snapshots
        self.error = error
    }

    func all() throws -> [AccountSnapshot] { try resolved() }
    func unarchived() throws -> [AccountSnapshot] { try resolved().filter { !$0.isArchived } }
    func byID(_ id: UUID) throws -> AccountSnapshot? { try resolved().first { $0.id == id } }

    private func resolved() throws -> [AccountSnapshot] {
        if let error { throw error }
        return snapshots
    }
}

/// Array-backed ``CategoryRepository``, optionally failing.
///
/// Note what it does *not* do: filter by kind. That rule belongs to
/// `CategoryKind.allows(_:)` applied in the view model, and a double that applied
/// it here would hide a missing filter rather than expose one.
@MainActor
private final class FakeCategoryRepository: CategoryRepository {
    private let snapshots: [CategorySnapshot]
    private let error: Error?

    init(snapshots: [CategorySnapshot], error: Error? = nil) {
        self.snapshots = snapshots
        self.error = error
    }

    func all() throws -> [CategorySnapshot] { try resolved() }
    func unarchived() throws -> [CategorySnapshot] { try resolved().filter { !$0.isArchived } }
    func byID(_ id: UUID) throws -> CategorySnapshot? { try resolved().first { $0.id == id } }

    private func resolved() throws -> [CategorySnapshot] {
        if let error { throw error }
        return snapshots
    }
}
