import XCTest
@testable import Baseline

/// Every expected value below is hand-derived from the rules documented on
/// the validator under test and the constants in `ValidationRules`, not
/// copied from the implementation -- see `MoneyTests` for the same
/// convention applied to `Money`.
final class ValidationTests: XCTestCase {

    // MARK: - Fixtures

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    /// A fixed "now" with no relationship to the day the test happens to
    /// run: 2026-06-15T12:00:00Z.
    private func fixedNow(_ calendar: Calendar) throws -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = 12
        return try XCTUnwrap(calendar.date(from: components))
    }

    private func validTransactionDraft() -> TransactionDraft {
        TransactionDraft(
            amount: Money(minorUnits: 1_000),
            kind: .expense,
            date: Date(timeIntervalSinceReferenceDate: 0),
            accountID: UUID(),
            categoryID: UUID()
        )
    }

    private func validAccountDraft(name: String = "Checking") -> AccountDraft {
        AccountDraft(
            name: name,
            kind: .cash,
            openingBalance: .zero,
            currencyCode: "USD",
            symbolName: "wallet.fill",
            colorHex: "#0F5257"
        )
    }

    private func validCategoryDraft(name: String = "Groceries", kind: CategoryKind = .expense) -> CategoryDraft {
        CategoryDraft(name: name, kind: kind, symbolName: "cart.fill", colorHex: "#0F5257")
    }

    private func validBudgetDraft(name: String = "Groceries Budget") -> BudgetDraft {
        BudgetDraft(
            name: name,
            startMonth: MonthKey(year: 2026, month: 1),
            colorHex: "#0F5257",
            limits: [BudgetLimitDraft(categoryID: UUID(), limit: Money(minorUnits: 10_000))]
        )
    }

    private func validRecurringDraft() -> RecurringRuleDraft {
        RecurringRuleDraft(
            name: "Netflix",
            amount: Money(minorUnits: 1_599),
            kind: .expense,
            cadence: .monthly,
            anchorDate: Date(timeIntervalSinceReferenceDate: 0)
        )
    }

    // MARK: - Valid drafts return no errors

    func testValidTransactionDraftHasNoErrors() {
        XCTAssertEqual(TransactionDraftValidator().validate(validTransactionDraft()), [])
    }

    func testValidAccountDraftHasNoErrors() {
        XCTAssertEqual(AccountDraftValidator().validate(validAccountDraft()), [])
    }

    func testValidCategoryDraftHasNoErrors() {
        XCTAssertEqual(CategoryDraftValidator().validate(validCategoryDraft()), [])
    }

    func testValidBudgetDraftHasNoErrors() {
        XCTAssertEqual(BudgetDraftValidator().validate(validBudgetDraft()), [])
    }

    func testValidRecurringRuleDraftHasNoErrors() {
        XCTAssertEqual(RecurringRuleDraftValidator().validate(validRecurringDraft()), [])
    }

    // MARK: - Name rules (shared by every validator with a name field)

    func testEmptyNameIsRejected() {
        var draft = validAccountDraft()
        draft.name = ""
        XCTAssertEqual(AccountDraftValidator().validate(draft), [.emptyName])
    }

    func testWhitespaceOnlyNameIsRejected() {
        var draft = validCategoryDraft()
        draft.name = "   "
        XCTAssertEqual(CategoryDraftValidator().validate(draft), [.emptyName])
    }

    func testNameExactlyAtMaxLengthIsValid() {
        var draft = validBudgetDraft()
        draft.name = String(repeating: "a", count: ValidationRules.maxNameLength)
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [])
    }

    func testNameOneOverMaxLengthIsRejected() {
        var draft = validRecurringDraft()
        draft.name = String(repeating: "a", count: ValidationRules.maxNameLength + 1)
        XCTAssertEqual(RecurringRuleDraftValidator().validate(draft), [.nameTooLong])
    }

    func testNameWithSurroundingWhitespaceIsMeasuredTrimmed() {
        // Padding a max-length name with whitespace must not push it over the
        // limit, because the length check runs on the trimmed value.
        var draft = validAccountDraft()
        draft.name = "  " + String(repeating: "a", count: ValidationRules.maxNameLength) + "  "
        XCTAssertEqual(AccountDraftValidator().validate(draft), [])
    }

    // MARK: - Transaction: amount

    func testZeroAmountTransactionIsRejected() {
        var draft = validTransactionDraft()
        draft.amount = .zero
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [.nonPositiveAmount])
    }

    func testNegativeAmountTransactionIsRejected() {
        var draft = validTransactionDraft()
        draft.amount = Money(minorUnits: -1)
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [.nonPositiveAmount])
    }

    func testAmountExactlyAtMaxIsValid() {
        var draft = validTransactionDraft()
        draft.amount = Money(minorUnits: ValidationRules.maxAmountMinorUnits)
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [])
    }

    func testAmountOneOverMaxIsRejected() {
        var draft = validTransactionDraft()
        draft.amount = Money(minorUnits: ValidationRules.maxAmountMinorUnits + 1)
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [.amountTooLarge])
    }

    // MARK: - Transaction: relationships

    func testMissingAccountIsRejected() {
        var draft = validTransactionDraft()
        draft.accountID = nil
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [.missingAccount])
    }

    func testMissingCategoryIsRejected() {
        var draft = validTransactionDraft()
        draft.categoryID = nil
        XCTAssertEqual(TransactionDraftValidator().validate(draft), [.missingCategory])
    }

    func testExpenseTransactionInIncomeOnlyCategoryIsRejected() throws {
        let draft = TransactionDraft(
            amount: Money(minorUnits: 500),
            kind: .expense,
            date: Date(timeIntervalSinceReferenceDate: 0),
            accountID: UUID(),
            categoryID: UUID()
        )
        let category = CategorySnapshot(name: "Salary", kind: .income)
        let calendar = utcCalendar()
        let errors = TransactionDraftValidator().validate(
            draft,
            category: category,
            now: try fixedNow(calendar),
            calendar: calendar
        )
        XCTAssertEqual(errors, [.categoryKindMismatch])
    }

    /// Money in on a spending category is a refund into its envelope.
    func testIncomeTransactionInSpendingCategoryIsARefund() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        let draft = TransactionDraft(
            amount: Money(minorUnits: 500), kind: .income, date: now, accountID: UUID(), categoryID: UUID()
        )
        let errors = TransactionDraftValidator().validate(
            draft, category: CategorySnapshot(name: "Rent", kind: .expense), now: now, calendar: calendar
        )
        XCTAssertFalse(errors.contains(.categoryKindMismatch))
    }

    func testBothKindCategoryAcceptsEitherTransactionKind() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        let category = CategorySnapshot(name: "Transfers", kind: .both)

        for kind in [TransactionKind.expense, TransactionKind.income] {
            let draft = TransactionDraft(
                amount: Money(minorUnits: 500),
                kind: kind,
                date: now,
                accountID: UUID(),
                categoryID: UUID()
            )
            let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
            XCTAssertEqual(errors, [], "kind \(kind) should be accepted by a .both category")
        }
    }

    // MARK: - Transaction: date window (explicit injected `now`)

    func testDateOfTodayIsValid() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        var draft = validTransactionDraft()
        draft.date = now
        let category = CategorySnapshot(name: "Groceries", kind: .both)
        let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
        XCTAssertEqual(errors, [])
    }

    func testDateAtMaxFutureDaysIsValid() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        var draft = validTransactionDraft()
        draft.date = try XCTUnwrap(calendar.date(byAdding: .day, value: ValidationRules.maxFutureDays, to: now))
        let category = CategorySnapshot(name: "Groceries", kind: .both)
        let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
        XCTAssertEqual(errors, [])
    }

    func testDateOneDayPastMaxFutureDaysIsRejected() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        var draft = validTransactionDraft()
        draft.date = try XCTUnwrap(
            calendar.date(byAdding: .day, value: ValidationRules.maxFutureDays + 1, to: now)
        )
        let category = CategorySnapshot(name: "Groceries", kind: .both)
        let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
        XCTAssertEqual(errors, [.dateTooFarInFuture])
    }

    func testDateAtMaxPastYearsIsValid() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        var draft = validTransactionDraft()
        draft.date = try XCTUnwrap(calendar.date(byAdding: .year, value: -ValidationRules.maxPastYears, to: now))
        let category = CategorySnapshot(name: "Groceries", kind: .both)
        let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
        XCTAssertEqual(errors, [])
    }

    func testDateBeyondMaxPastYearsIsRejected() throws {
        let calendar = utcCalendar()
        let now = try fixedNow(calendar)
        var draft = validTransactionDraft()
        draft.date = try XCTUnwrap(
            calendar.date(byAdding: .year, value: -(ValidationRules.maxPastYears + 1), to: now)
        )
        let category = CategorySnapshot(name: "Groceries", kind: .both)
        let errors = TransactionDraftValidator().validate(draft, category: category, now: now, calendar: calendar)
        XCTAssertEqual(errors, [.dateTooFarInPast])
    }

    // MARK: - Report-everything contract

    func testDraftWrongInThreeWaysReturnsThreeErrors() {
        let draft = TransactionDraft(
            amount: Money(minorUnits: -100),
            kind: .expense,
            date: Date(timeIntervalSinceReferenceDate: 0),
            accountID: nil,
            categoryID: nil
        )
        let errors = TransactionDraftValidator().validate(draft)
        XCTAssertEqual(errors.count, 3)
        XCTAssertEqual(Set(errors), Set([.nonPositiveAmount, .missingAccount, .missingCategory]))
    }

    // MARK: - Account: opening balance may be negative

    func testNegativeOpeningBalanceIsValid() {
        var draft = validAccountDraft()
        draft.openingBalance = Money(minorUnits: -50_000)
        XCTAssertEqual(AccountDraftValidator().validate(draft), [])
    }

    func testAbsurdOpeningBalanceMagnitudeIsRejectedRegardlessOfSign() {
        var negative = validAccountDraft()
        negative.openingBalance = Money(minorUnits: -(ValidationRules.maxAmountMinorUnits + 1))
        XCTAssertEqual(AccountDraftValidator().validate(negative), [.amountTooLarge])

        var positive = validAccountDraft()
        positive.openingBalance = Money(minorUnits: ValidationRules.maxAmountMinorUnits + 1)
        XCTAssertEqual(AccountDraftValidator().validate(positive), [.amountTooLarge])
    }

    // MARK: - Account: currency code

    func testLowercaseCurrencyCodeIsRejected() {
        var draft = validAccountDraft()
        draft.currencyCode = "usd"
        XCTAssertEqual(AccountDraftValidator().validate(draft), [.invalidCurrencyCode])
    }

    func testTwoLetterCurrencyCodeIsRejected() {
        var draft = validAccountDraft()
        draft.currencyCode = "US"
        XCTAssertEqual(AccountDraftValidator().validate(draft), [.invalidCurrencyCode])
    }

    func testFourLetterCurrencyCodeIsRejected() {
        var draft = validAccountDraft()
        draft.currencyCode = "USDD"
        XCTAssertEqual(AccountDraftValidator().validate(draft), [.invalidCurrencyCode])
    }

    func testUppercaseThreeLetterCurrencyCodeIsValid() {
        var draft = validAccountDraft()
        draft.currencyCode = "USD"
        XCTAssertEqual(AccountDraftValidator().validate(draft), [])
    }

    // MARK: - Hex colour syntax

    func testSixDigitHexIsValid() {
        XCTAssertTrue(ValidationRules.isValidColorHex("#0F5257"))
    }

    func testEightDigitHexWithAlphaIsValid() {
        XCTAssertTrue(ValidationRules.isValidColorHex("#0F5257FF"))
    }

    func testHexWithoutHashIsInvalid() {
        XCTAssertFalse(ValidationRules.isValidColorHex("0F5257"))
    }

    func testHexWithFiveDigitsIsInvalid() {
        XCTAssertFalse(ValidationRules.isValidColorHex("#0F525"))
    }

    func testHexWithNonHexCharactersIsInvalid() {
        XCTAssertFalse(ValidationRules.isValidColorHex("#GGGGGG"))
    }

    func testEmptyHexIsInvalid() {
        XCTAssertFalse(ValidationRules.isValidColorHex(""))
    }

    // MARK: - Budget: month range

    func testBudgetEndMonthBeforeStartMonthIsRejected() {
        var draft = validBudgetDraft()
        draft.startMonth = MonthKey(year: 2026, month: 6)
        draft.endMonth = MonthKey(year: 2026, month: 5)
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [.budgetEndBeforeStart])
    }

    func testBudgetEndMonthEqualToStartMonthIsValid() {
        var draft = validBudgetDraft()
        draft.startMonth = MonthKey(year: 2026, month: 6)
        draft.endMonth = MonthKey(year: 2026, month: 6)
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [])
    }

    // MARK: - Budget: limits

    func testBudgetWithNoLimitsIsRejected() {
        var draft = validBudgetDraft()
        draft.limits = []
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [.noBudgetLimits])
    }

    func testBudgetWithDuplicateCategoryLimitIsRejected() {
        let categoryID = UUID()
        var draft = validBudgetDraft()
        draft.limits = [
            BudgetLimitDraft(categoryID: categoryID, limit: Money(minorUnits: 1_000)),
            BudgetLimitDraft(categoryID: categoryID, limit: Money(minorUnits: 2_000)),
        ]
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [.duplicateBudgetLimitCategory])
    }

    func testBudgetWithNegativeLimitIsRejected() {
        var draft = validBudgetDraft()
        draft.limits = [BudgetLimitDraft(categoryID: UUID(), limit: Money(minorUnits: -1))]
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [.negativeLimit])
    }

    func testBudgetWithZeroLimitIsValid() {
        var draft = validBudgetDraft()
        draft.limits = [BudgetLimitDraft(categoryID: UUID(), limit: .zero)]
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [])
    }

    func testBudgetWithNegativeTotalLimitIsRejected() {
        var draft = validBudgetDraft()
        draft.totalLimit = Money(minorUnits: -1)
        XCTAssertEqual(BudgetDraftValidator().validate(draft), [.negativeAmount])
    }

    // MARK: - Recurring: end date

    func testRecurringEndDateBeforeAnchorDateIsRejected() throws {
        let calendar = utcCalendar()
        var draft = validRecurringDraft()
        draft.anchorDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
        draft.endDate = try XCTUnwrap(
            calendar.date(byAdding: .day, value: -1, to: draft.anchorDate)
        )
        XCTAssertEqual(RecurringRuleDraftValidator().validate(draft), [.recurringEndBeforeAnchor])
    }

    func testRecurringEndDateEqualToAnchorDateIsValid() {
        var draft = validRecurringDraft()
        draft.anchorDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
        draft.endDate = draft.anchorDate
        XCTAssertEqual(RecurringRuleDraftValidator().validate(draft), [])
    }

    // MARK: - ValidationError.message contract

    func testEveryValidationErrorHasASafeUserFacingMessage() {
        // Substrings that would leak an implementation detail rather than
        // read as something a person wrote on purpose.
        let forbiddenSubstrings = [
            "nil", "Optional", "Error",
            "TransactionDraft", "AccountDraft", "CategoryDraft", "BudgetDraft",
            "BudgetLimitDraft", "RecurringRuleDraft", "ValidationError",
            "Money", "UUID", "CategoryKind", "TransactionKind", "AccountKind",
            "MonthKey", "CategorySnapshot",
        ]

        for error in ValidationError.allCases {
            let message = error.message
            XCTAssertFalse(message.isEmpty, "\(error) has an empty message")
            for forbidden in forbiddenSubstrings {
                XCTAssertFalse(
                    message.contains(forbidden),
                    "\(error).message (\"\(message)\") contains forbidden substring \"\(forbidden)\""
                )
            }
        }
    }

    func testValidationErrorCaseCountMatchesSpecifiedCoverage() {
        // Pins the exact set of rules this task specified, so an
        // accidentally removed or renamed case is caught here rather than
        // discovered by a missing message somewhere else.
        XCTAssertEqual(ValidationError.allCases.count, 18)
    }
}
