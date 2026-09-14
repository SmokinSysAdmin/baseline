import Foundation
@testable import Baseline

/// Ergonomic builders for every domain snapshot type, so later test suites
/// can construct fixtures without repeating each snapshot's full
/// memberwise-init boilerplate.
///
/// Every builder mirrors the app's own "no ambient time" discipline: any
/// property that is a `Date` (`date`, `anchorDate`) is a required
/// parameter, never defaulted to "now" -- a caller that wants a fixture
/// dated in the past or future has to say so explicitly, the same way
/// production code has to be handed a `DateProviding` or an explicit
/// `calendar` rather than reaching for `Date()`. Every other property has a
/// small, deliberately boring default so a test that only cares about one
/// or two fields can omit the rest.
enum SnapshotFixtures {
    static func makeTransaction(
        id: UUID = UUID(),
        amount: Money = Money(minorUnits: 1_000),
        kind: TransactionKind = .expense,
        date: Date,
        note: String = "",
        payee: String = "",
        accountID: UUID? = nil,
        accountName: String = "",
        categoryID: UUID? = nil,
        categoryName: String = "",
        categorySymbolName: String = "",
        categoryColorHex: String = "",
        currencyCode: String = "USD",
        originRuleID: UUID? = nil
    ) -> TransactionSnapshot {
        TransactionSnapshot(
            id: id,
            amount: amount,
            kind: kind,
            date: date,
            note: note,
            payee: payee,
            accountID: accountID,
            accountName: accountName,
            categoryID: categoryID,
            categoryName: categoryName,
            categorySymbolName: categorySymbolName,
            categoryColorHex: categoryColorHex,
            currencyCode: currencyCode,
            originRuleID: originRuleID
        )
    }

    static func makeAccount(
        id: UUID = UUID(),
        name: String = "Checking",
        kind: AccountKind = .cash,
        openingBalance: Money = .zero,
        currencyCode: String = "USD",
        symbolName: String = "",
        colorHex: String = "",
        sortIndex: Int = 0,
        isArchived: Bool = false
    ) -> AccountSnapshot {
        AccountSnapshot(
            id: id,
            name: name,
            kind: kind,
            openingBalance: openingBalance,
            currencyCode: currencyCode,
            symbolName: symbolName,
            colorHex: colorHex,
            sortIndex: sortIndex,
            isArchived: isArchived
        )
    }

    static func makeCategory(
        id: UUID = UUID(),
        name: String = "Groceries",
        kind: CategoryKind = .expense,
        symbolName: String = "",
        colorHex: String = "",
        isSystem: Bool = false,
        sortIndex: Int = 0,
        isArchived: Bool = false
    ) -> CategorySnapshot {
        CategorySnapshot(
            id: id,
            name: name,
            kind: kind,
            symbolName: symbolName,
            colorHex: colorHex,
            isSystem: isSystem,
            sortIndex: sortIndex,
            isArchived: isArchived
        )
    }

    static func makeBudgetLimit(
        id: UUID = UUID(),
        limit: Money = Money(minorUnits: 10_000),
        categoryID: UUID? = nil,
        categoryName: String = "",
        categorySymbolName: String = "",
        categoryColorHex: String = "",
        sortIndex: Int = 0
    ) -> BudgetLimitSnapshot {
        BudgetLimitSnapshot(
            id: id,
            limit: limit,
            categoryID: categoryID,
            categoryName: categoryName,
            categorySymbolName: categorySymbolName,
            categoryColorHex: categoryColorHex,
            sortIndex: sortIndex
        )
    }

    static func makeBudget(
        id: UUID = UUID(),
        name: String = "Budget",
        startMonth: MonthKey,
        endMonth: MonthKey? = nil,
        repeatsMonthly: Bool = true,
        totalLimit: Money? = nil,
        colorHex: String = "",
        isActive: Bool = true,
        limits: [BudgetLimitSnapshot] = []
    ) -> BudgetSnapshot {
        BudgetSnapshot(
            id: id,
            name: name,
            startMonth: startMonth,
            endMonth: endMonth,
            repeatsMonthly: repeatsMonthly,
            totalLimit: totalLimit,
            colorHex: colorHex,
            isActive: isActive,
            limits: limits
        )
    }

    static func makeRecurringRule(
        id: UUID = UUID(),
        name: String = "Rule",
        amount: Money = Money(minorUnits: 1_000),
        kind: TransactionKind = .expense,
        cadence: RecurrenceCadence = .monthly,
        anchorDate: Date,
        occurrenceIndex: Int = 0,
        endDate: Date? = nil,
        isActive: Bool = true,
        autoPost: Bool = false,
        note: String = "",
        accountID: UUID? = nil,
        categoryID: UUID? = nil
    ) -> RecurringRuleSnapshot {
        RecurringRuleSnapshot(
            id: id,
            name: name,
            amount: amount,
            kind: kind,
            cadence: cadence,
            anchorDate: anchorDate,
            occurrenceIndex: occurrenceIndex,
            endDate: endDate,
            isActive: isActive,
            autoPost: autoPost,
            note: note,
            accountID: accountID,
            categoryID: categoryID
        )
    }
}
