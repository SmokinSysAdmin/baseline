import XCTest
@testable import Baseline

/// Transfers move money between the household's own accounts. They change
/// each account's balance and nothing else: no category, no spending, no
/// income. Expected figures are hand-computed.
final class TransferTests: XCTestCase {
    private let calendar = TestCalendar.utc
    private var day: Date { TestCalendar.date(2027, 2, 15, calendar: calendar) }
    private var range: DateRange {
        DateRange(
            start: TestCalendar.date(2027, 1, 1, calendar: calendar),
            end: TestCalendar.date(2027, 4, 1, calendar: calendar)
        )
    }

    func testRawValuesMatchTheServer() {
        XCTAssertEqual(TransactionKind.transferIn.rawValue, "transfer_in")
        XCTAssertEqual(TransactionKind(rawValue: "transfer_out"), .transferOut)
    }

    func testSignsAndTransferFlag() {
        XCTAssertEqual(TransactionKind.transferIn.sign, 1)
        XCTAssertEqual(TransactionKind.transferOut.sign, -1)
        XCTAssertTrue(TransactionKind.transferIn.isTransfer)
        XCTAssertFalse(TransactionKind.income.isTransfer)
        XCTAssertEqual(TransactionKind.spendingKinds, [.expense, .income])
    }

    func testAPaymentMovesBothBalances() {
        // Chequing $500 - $200 out = $300; Visa owes $250, + $200 in = owes $50.
        let chequing = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 50_000))
        let visa = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: -25_000))
        let out = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 20_000), kind: .transferOut, date: day, accountID: chequing.id
        )
        let into = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 20_000), kind: .transferIn, date: day, accountID: visa.id
        )
        let balances = AccountBalanceCalculator().balances(for: [chequing, visa], transactions: [out, into])
        XCTAssertEqual(balances[chequing.id], Money(minorUnits: 30_000))
        XCTAssertEqual(balances[visa.id], Money(minorUnits: -5_000))
    }

    func testTransfersAreNeitherIncomeNorSpending() {
        let transfers = [
            SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 20_000), kind: .transferOut, date: day),
            SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 20_000), kind: .transferIn, date: day),
        ]
        let spend = SnapshotFixtures.makeTransaction(amount: Money(minorUnits: 1_000), kind: .expense, date: day)
        let summary = CashflowSummaryCalculator().summary(transactions: transfers + [spend], in: range)
        XCTAssertEqual(summary.income, .zero)
        XCTAssertEqual(summary.expenses, Money(minorUnits: 1_000))
    }

    func testNoCategoryKindAllowsATransfer() {
        for kind in CategoryKind.allCases {
            XCTAssertFalse(kind.allows(.transferIn))
            XCTAssertFalse(kind.allows(.transferOut))
        }
    }

    func testATransferNeedsNoCategoryAndRefusesOne() {
        var draft = TransactionDraft(
            amount: Money(minorUnits: 1_000), kind: .transferOut,
            date: Date(timeIntervalSinceReferenceDate: 0), accountID: UUID(), categoryID: nil
        )
        let validator = TransactionDraftValidator()
        XCTAssertFalse(validator.validate(draft).contains(.missingCategory))
        draft.categoryID = UUID()
        XCTAssertTrue(validator.validate(draft).contains(.categoryKindMismatch))
    }

    func testTransfersAreSignedForDisplay() {
        let formatter = MoneyFormatter(currencyCode: "USD", locale: Locale(identifier: "en_US"), signStyle: .alwaysShowPlus)
        XCTAssertTrue(formatter.string(for: Money(minorUnits: 500), kind: .transferOut).contains("-"))
        XCTAssertFalse(formatter.string(for: Money(minorUnits: 500), kind: .transferIn).contains("-"))
    }
}
