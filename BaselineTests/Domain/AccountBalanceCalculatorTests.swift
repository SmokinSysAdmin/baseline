import XCTest
@testable import Baseline

/// Every expected balance below is hand-computed as
/// `openingBalance + sum(signedAmount for matching transactions)`, using
/// `TransactionKind.sign` (`+1` income, `-1` expense) directly from its own
/// doc comment -- never derived by running `AccountBalanceCalculator`
/// itself.
final class AccountBalanceCalculatorTests: XCTestCase {
    private let calculator = AccountBalanceCalculator()
    private let calendar = TestCalendar.utc

    private var day: Date { TestCalendar.date(2027, 6, 1, calendar: calendar) }

    // MARK: - No transactions

    func testOpeningBalanceWithNoTransactionsIsUnchanged() {
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 5_000))
        let result = calculator.balance(of: account, transactions: [])
        XCTAssertEqual(result, Money(minorUnits: 5_000))
    }

    // MARK: - Single transaction

    func testOpeningBalancePlusOneExpenseSubtracts() {
        // $100.00 opening - $30.00 expense = $70.00
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000))
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 3_000),
            kind: .expense,
            date: day,
            accountID: account.id
        )
        let result = calculator.balance(of: account, transactions: [expense])
        XCTAssertEqual(result, Money(minorUnits: 7_000))
    }

    func testOpeningBalancePlusOneIncomeAdds() {
        // $100.00 opening + $25.00 income = $125.00
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000))
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 2_500),
            kind: .income,
            date: day,
            accountID: account.id
        )
        let result = calculator.balance(of: account, transactions: [income])
        XCTAssertEqual(result, Money(minorUnits: 12_500))
    }

    // MARK: - Mixed transactions

    func testMixedIncomeAndExpenseNetTogether() {
        // $100.00 opening - $40.00 expense + $15.00 income = $75.00
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000))
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 4_000), kind: .expense, date: day, accountID: account.id
        )
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_500), kind: .income, date: day, accountID: account.id
        )
        let result = calculator.balance(of: account, transactions: [expense, income])
        XCTAssertEqual(result, Money(minorUnits: 7_500))
    }

    // MARK: - Overdrawn (negative) balance

    func testExpenseLargerThanOpeningBalanceProducesNegativeBalance() {
        // $10.00 opening - $50.00 expense = -$40.00
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 1_000))
        let expense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 5_000), kind: .expense, date: day, accountID: account.id
        )
        let result = calculator.balance(of: account, transactions: [expense])
        XCTAssertEqual(result, Money(minorUnits: -4_000))
        XCTAssertTrue(result.isNegative)
    }

    // MARK: - Cross-account and unassigned exclusion

    func testTransactionBelongingToADifferentAccountIsExcluded() {
        let accountA = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000))
        let accountB = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 500))
        let expenseOnB = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 4_000), kind: .expense, date: day, accountID: accountB.id
        )
        let result = calculator.balance(of: accountA, transactions: [expenseOnB])
        XCTAssertEqual(result, Money(minorUnits: 10_000))
    }

    func testTransactionWithNilAccountIDIsExcludedFromEveryAccountBalance() {
        // Simulates a transaction orphaned by a hard-deleted account: it
        // must never be silently folded into some other account's balance.
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000))
        let orphaned = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 3_000), kind: .expense, date: day, accountID: nil
        )
        let result = calculator.balance(of: account, transactions: [orphaned])
        XCTAssertEqual(result, Money(minorUnits: 10_000))
    }

    // MARK: - Archived accounts still compute

    func testArchivedAccountStillComputesABalance() {
        // $20.00 opening + $5.00 income = $25.00
        let account = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 2_000), isArchived: true)
        let income = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 500), kind: .income, date: day, accountID: account.id
        )
        let result = calculator.balance(of: account, transactions: [income])
        XCTAssertEqual(result, Money(minorUnits: 2_500))
    }

    // MARK: - balances(for:transactions:)

    func testBalancesReturnsOneEntryPerAccountIncludingZeroTransactionAccounts() {
        let accountA = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 1_000))
        let accountB = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 2_000))
        let incomeOnA = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 500), kind: .income, date: day, accountID: accountA.id
        )
        let result = calculator.balances(for: [accountA, accountB], transactions: [incomeOnA])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[accountA.id], Money(minorUnits: 1_500))
        XCTAssertEqual(result[accountB.id], Money(minorUnits: 2_000))
    }

    // MARK: - combinedTotal

    func testCombinedTotalSumsTheDictionary() {
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let balances: [UUID: Money] = [
            idA: Money(minorUnits: 1_000),
            idB: Money(minorUnits: 2_000),
            idC: Money(minorUnits: -500),
        ]
        let result = calculator.combinedTotal(balances: balances)
        XCTAssertEqual(result, Money(minorUnits: 2_500))
    }

    // MARK: - combinedTotals: multi-currency separation

    func testCombinedTotalsKeepsTwoCurrenciesSeparate() {
        let usdAccount = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 10_000), currencyCode: "USD")
        let eurAccount = SnapshotFixtures.makeAccount(openingBalance: Money(minorUnits: 5_000), currencyCode: "EUR")
        let usdExpense = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 2_000), kind: .expense, date: day, accountID: usdAccount.id, currencyCode: "USD"
        )
        let eurIncome = SnapshotFixtures.makeTransaction(
            amount: Money(minorUnits: 1_000), kind: .income, date: day, accountID: eurAccount.id, currencyCode: "EUR"
        )
        let result = calculator.combinedTotals(for: [usdAccount, eurAccount], transactions: [usdExpense, eurIncome])

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result["USD"], Money(minorUnits: 8_000))
        XCTAssertEqual(result["EUR"], Money(minorUnits: 6_000))
        // Neither total may include the other currency's money.
        XCTAssertNotEqual(result["USD"], result["EUR"])
    }

    // MARK: - Empty inputs

    func testEmptyAccountsAndTransactionsProduceEmptyResults() {
        XCTAssertEqual(calculator.balances(for: [], transactions: []), [:])
        XCTAssertEqual(calculator.combinedTotal(balances: [:]), .zero)
        XCTAssertEqual(calculator.combinedTotals(for: [], transactions: []), [:])
    }
}
