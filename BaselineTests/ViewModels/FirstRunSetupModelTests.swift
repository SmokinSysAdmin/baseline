import PowerSync
import XCTest
@testable import Baseline

/// First-run setup: the choices the screens collect, and what saving them
/// writes, against a real in-memory ledger.
@MainActor
final class FirstRunSetupModelTests: XCTestCase {

    private var database: (any PowerSyncDatabaseProtocol)!
    private var service: HouseholdSetupService!
    private let household = UUID()

    override func setUp() async throws {
        database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        service = HouseholdSetupService(writer: LedgerWriter(database: database, householdID: household))
    }

    override func tearDown() async throws {
        try await database.close()
        database = nil
        service = nil
    }

    private func count(_ table: String, where clause: String = "1 = 1") async throws -> Int {
        try await database.get(sql: "SELECT count(*) FROM \(table) WHERE \(clause)", parameters: []) { row in
            try row.getInt(index: 0)
        }
    }

    // MARK: - Starter list

    func testEveryStarterCategoryIsValidAndHasAKnownIcon() {
        let validator = CategoryDraftValidator()
        for category in StarterCatalog.allCategories {
            XCTAssertEqual(validator.validate(category), [], category.name)
            XCTAssertEqual(IconCatalog.resolved(category.symbolName), category.symbolName, category.name)
        }
        XCTAssertEqual(StarterCatalog.allCategories.count, 17)
    }

    // MARK: - Choices

    func testChangingTheCurrencyMovesAccountsThatStillUseTheOldOne() {
        let model = FirstRunSetupModel(currency: "USD")
        model.addAccount()
        model.accounts[1].currencyCode = "EUR"

        model.currency = "CAD"

        XCTAssertEqual(model.accounts.map(\.currencyCode), ["CAD", "EUR"],
                       "an account deliberately set to another currency keeps it")
    }

    func testAnOwedBalanceIsSavedAsNegative() {
        var account = SetupAccount(name: "Visa", kind: .card, currencyCode: "CAD")
        account.balance.text = "12.50"
        account.isOwed = true

        XCTAssertEqual(account.draft.openingBalance, Money(minorUnits: -1_250))
        XCTAssertEqual(account.draft.symbolName, "creditcard.fill")
    }

    func testTheLastAccountCannotBeRemoved() {
        let model = FirstRunSetupModel(currency: "CAD")
        model.removeAccount(model.accounts[0].id)
        XCTAssertEqual(model.accounts.count, 1)
    }

    func testAnUnnamedAccountBlocksContinuing() {
        let model = FirstRunSetupModel(currency: "CAD")
        model.step = .accounts
        model.addAccount()
        XCTAssertFalse(model.canContinue)
        model.accounts[1].name = "Visa"
        XCTAssertTrue(model.canContinue)
    }

    func testDuplicateOrReservedCategoryNamesAreRefused() {
        let model = FirstRunSetupModel(currency: "CAD")
        model.addCategory(name: "groceries", kind: .expense, symbolName: "cart.fill", colorHex: "#1F6F78")
        XCTAssertFalse(model.categoryErrors.isEmpty, "matches the suggested Groceries")

        model.removeCustomCategory(model.categories.last!.id)
        model.addCategory(name: "Uncategorized", kind: .both, symbolName: "tag.fill", colorHex: "#5C6B6E")
        XCTAssertFalse(model.categoryErrors.isEmpty, "Uncategorized always exists already")
    }

    func testSwitchingASuggestionOffLeavesItOut() {
        let model = FirstRunSetupModel(currency: "CAD")
        let pets = model.categories.firstIndex { $0.draft.name == "Pets" }!
        model.categories[pets].isIncluded = false
        XCTAssertFalse(model.includedCategories.contains { $0.name == "Pets" })
        XCTAssertEqual(model.includedCategories.count, 16)
    }

    // MARK: - Saving

    func testFinishingSavesTheChosenAccountsAndCategories() async throws {
        let model = FirstRunSetupModel(currency: "CAD")
        model.accounts[0].balance.text = "500"
        model.addAccount()
        model.accounts[1].name = "Visa"
        model.accounts[1].balance.text = "120"
        model.accounts[1].isOwed = true
        model.categories[0].isIncluded = false
        model.addCategory(name: "Kids", kind: .expense, symbolName: "tag.fill", colorHex: "#1F6F78")

        let finished = await model.finish(using: service)

        XCTAssertTrue(finished)
        let accounts = try await count("accounts", where: "currency_code = 'CAD'")
        XCTAssertEqual(accounts, 2)
        let owed = try await count("accounts", where: "opening_balance_minor_units = -12000")
        XCTAssertEqual(owed, 1)
        let categories = try await count("categories")
        XCTAssertEqual(categories, 17, "16 kept suggestions plus Kids")
    }

    func testFinishingSavesEnvelopeAmountsForSpendingCategoriesOnly() async throws {
        let model = FirstRunSetupModel(currency: "CAD")
        let spending = try XCTUnwrap(model.envelopeCategories.first)
        let income = try XCTUnwrap(model.categories.first { $0.draft.kind == .income })
        XCTAssertFalse(model.envelopeCategories.contains { $0.id == income.id })

        var field = MoneyFieldText()
        field.text = "450"
        model.envelopeAmounts[spending.id] = field
        XCTAssertEqual(model.filledEnvelopeCount, 1)

        let finished = await model.finish(using: service, today: "2026-12-24")

        XCTAssertTrue(finished)
        let starts = try await count("envelope_entries", where: "kind = 'start' AND amount_minor_units = 45000 AND as_of = '2026-12-24'")
        XCTAssertEqual(starts, 1)
        let all = try await count("envelope_entries")
        XCTAssertEqual(all, 1, "empty envelopes are left to fill later")
    }

    func testSkippingSavesTheDefaultsInTheChosenCurrency() async throws {
        let model = FirstRunSetupModel(currency: "EUR")
        let finished = await model.skip(using: service)

        XCTAssertTrue(finished)
        let cash = try await count("accounts", where: "name = 'Cash' AND currency_code = 'EUR' AND opening_balance_minor_units = 0")
        XCTAssertEqual(cash, 1)
        let categories = try await count("categories")
        XCTAssertEqual(categories, 17)
    }

    /// A second phone, or a second tap, must not add another set.
    func testSetupCannotRunTwice() async throws {
        let first = await FirstRunSetupModel(currency: "CAD").skip(using: service)
        XCTAssertTrue(first)

        let model = FirstRunSetupModel(currency: "CAD")
        let second = await model.finish(using: service)

        XCTAssertFalse(second)
        XCTAssertNotNil(model.errorMessage)
        let accounts = try await count("accounts")
        XCTAssertEqual(accounts, 1)
    }
}
