import Foundation
import SwiftData

/// Plain copies of every row in the pre-sync store, so the import can run inside
/// a PowerSync write transaction without touching SwiftData there.
struct LegacySnapshot: Sendable {

    struct AccountRow: Sendable {
        let id: UUID, name: String, kind: String, openingBalance: Int, currency: String
        let symbol: String, color: String, sortIndex: Int, isArchived: Bool, createdAt: Date
    }

    struct CategoryRow: Sendable {
        let id: UUID, name: String, kind: String, symbol: String, color: String
        let isSystem: Bool, sortIndex: Int, isArchived: Bool, createdAt: Date
    }

    struct RuleRow: Sendable {
        let id: UUID, name: String, amount: Int, kind: String, cadence: String, anchor: Date
        let occurrenceIndex: Int, nextDue: Date, end: Date?, isActive: Bool, autoPost: Bool
        let note: String, accountID: UUID?, categoryID: UUID?, createdAt: Date
    }

    struct EntryRow: Sendable {
        let id: UUID, amount: Int, kind: String, date: Date, note: String, payee: String
        let currency: String, originRuleID: UUID?, occurrenceKey: String
        let accountID: UUID?, categoryID: UUID?, createdAt: Date, updatedAt: Date
    }

    struct BudgetRow: Sendable {
        let id: UUID, name: String, startYear: Int, startMonth: Int, endYear: Int?, endMonth: Int?
        let repeatsMonthly: Bool, totalLimit: Int?, color: String, isActive: Bool, createdAt: Date
    }

    struct LimitRow: Sendable {
        let id: UUID, budgetID: UUID?, categoryID: UUID?, limit: Int, sortIndex: Int
    }

    let accounts: [AccountRow]
    let categories: [CategoryRow]
    let rules: [RuleRow]
    let entries: [EntryRow]
    let budgets: [BudgetRow]
    let limits: [LimitRow]

    @MainActor
    init(context: ModelContext) throws {
        accounts = try context.fetch(FetchDescriptor<AccountRecord>()).map {
            AccountRow(id: $0.id, name: $0.name, kind: $0.kindRaw, openingBalance: $0.openingBalanceMinorUnits,
                    currency: $0.currencyCode, symbol: $0.symbolName, color: $0.colorHex,
                    sortIndex: $0.sortIndex, isArchived: $0.isArchived, createdAt: $0.createdAt)
        }
        categories = try context.fetch(FetchDescriptor<CategoryRecord>()).map {
            CategoryRow(id: $0.id, name: $0.name, kind: $0.kindRaw, symbol: $0.symbolName, color: $0.colorHex,
                     isSystem: $0.isSystem, sortIndex: $0.sortIndex, isArchived: $0.isArchived, createdAt: $0.createdAt)
        }
        rules = try context.fetch(FetchDescriptor<RecurringRuleRecord>()).map {
            RuleRow(id: $0.id, name: $0.name, amount: $0.amountMinorUnits, kind: $0.kindRaw, cadence: $0.cadenceRaw,
                 anchor: $0.anchorDate, occurrenceIndex: $0.occurrenceIndex, nextDue: $0.nextDueDate,
                 end: $0.endDate, isActive: $0.isActive, autoPost: $0.autoPost, note: $0.note,
                 accountID: $0.account?.id, categoryID: $0.category?.id, createdAt: $0.createdAt)
        }
        entries = try context.fetch(FetchDescriptor<TransactionRecord>()).map {
            EntryRow(id: $0.id, amount: $0.amountMinorUnits, kind: $0.kindRaw, date: $0.date, note: $0.note,
                  payee: $0.payee, currency: $0.currencyCode, originRuleID: $0.originRuleID,
                  occurrenceKey: $0.occurrenceKey, accountID: $0.account?.id, categoryID: $0.category?.id,
                  createdAt: $0.createdAt, updatedAt: $0.updatedAt)
        }
        budgets = try context.fetch(FetchDescriptor<BudgetRecord>()).map {
            BudgetRow(id: $0.id, name: $0.name, startYear: $0.startYear, startMonth: $0.startMonth,
                   endYear: $0.endYear, endMonth: $0.endMonth, repeatsMonthly: $0.repeatsMonthly,
                   totalLimit: $0.totalLimitMinorUnits, color: $0.colorHex, isActive: $0.isActive,
                   createdAt: $0.createdAt)
        }
        limits = try context.fetch(FetchDescriptor<BudgetLimitRecord>()).map {
            LimitRow(id: $0.id, budgetID: $0.budget?.id, categoryID: $0.category?.id,
                  limit: $0.limitMinorUnits, sortIndex: $0.sortIndex)
        }
    }
}

/// What importing a ``LegacySnapshot`` into one household would do: which legacy
/// categories and accounts map onto existing ones, and which rows are new.
struct LegacyImportPlan {

    private(set) var summary = LegacyLedgerImporter.Summary()

    private let legacy: LegacySnapshot
    private var categoryIDs: [UUID: UUID] = [:]
    private var accountIDs: [UUID: UUID] = [:]
    private var newCategories: [LegacySnapshot.CategoryRow] = []
    private var newAccounts: [LegacySnapshot.AccountRow] = []
    private var newRules: [LegacySnapshot.RuleRow] = []
    private var newEntries: [LegacySnapshot.EntryRow] = []
    private var newBudgets: [LegacySnapshot.BudgetRow] = []
    private var newLimits: [LegacySnapshot.LimitRow] = []

    /// Whether the household's server-created categories have reached this
    /// phone. Every household has exactly one system category.
    static func householdIsSynced(_ tx: LedgerTransaction) throws -> Bool {
        !(try tx.ids("SELECT id FROM categories WHERE household_id = ? AND is_system = 1", [tx.household])).isEmpty
    }

    init(legacy: LegacySnapshot, tx: LedgerTransaction) throws {
        self.legacy = legacy

        let existingCategories = try tx.connection.getAll(
            sql: "SELECT id, lower(name), kind, is_system FROM categories WHERE household_id = ?",
            parameters: [tx.household]
        ) { row in (try row.getString(index: 0), try row.getString(index: 1), try row.getString(index: 2),
                    try row.getInt(index: 3) != 0) }
        for category in legacy.categories {
            if let match = existingCategories.first(where: { existing in
                existing.0 == category.id.ledgerText
                    || (category.isSystem && existing.3)
                    || (!category.isSystem && existing.1 == category.name.lowercased() && existing.2 == category.kind)
            }), let id = UUID(uuidString: match.0) {
                categoryIDs[category.id] = id
            } else {
                categoryIDs[category.id] = category.id
                newCategories.append(category)
            }
        }

        // An account is merged only when it is the same account in every way
        // that affects a balance: name, kind, currency and opening balance.
        // Otherwise it is imported alongside, so no balance is ever wrong.
        let existingAccounts = try tx.connection.getAll(
            sql: """
                SELECT id, lower(name), kind, currency_code, opening_balance_minor_units
                FROM accounts WHERE household_id = ?
                """,
            parameters: [tx.household]
        ) { row in (try row.getString(index: 0), try row.getString(index: 1), try row.getString(index: 2),
                    try row.getString(index: 3), try row.getInt(index: 4)) }
        for account in legacy.accounts {
            if let match = existingAccounts.first(where: { existing in
                existing.0 == account.id.ledgerText
                    || (existing.1 == account.name.lowercased() && existing.2 == account.kind
                        && existing.3 == account.currency && existing.4 == account.openingBalance)
            }), let id = UUID(uuidString: match.0) {
                accountIDs[account.id] = id
            } else {
                accountIDs[account.id] = account.id
                newAccounts.append(account)
            }
        }

        let ruleIDs = try Self.existing("recurring_rules", tx)
        newRules = legacy.rules.filter { !ruleIDs.contains($0.id.ledgerText) }
        let entryIDs = try Self.existing("transactions", tx)
        let postedKeys = Set(try tx.ids(
            "SELECT occurrence_key FROM transactions WHERE household_id = ? AND occurrence_key <> ''", [tx.household]
        ))
        // An occurrence another phone already posted is the same money; skip it.
        newEntries = legacy.entries.filter {
            !entryIDs.contains($0.id.ledgerText) && ($0.occurrenceKey.isEmpty || !postedKeys.contains($0.occurrenceKey))
        }
        let budgetIDs = try Self.existing("budgets", tx)
        newBudgets = legacy.budgets.filter { !budgetIDs.contains($0.id.ledgerText) }
        let limitIDs = try Self.existing("budget_limits", tx)
        let importedBudgets = Set(newBudgets.map(\.id))
        newLimits = legacy.limits.filter { limit in
            guard let budget = limit.budgetID else { return false }
            return importedBudgets.contains(budget) && !limitIDs.contains(limit.id.ledgerText)
        }

        summary = LegacyLedgerImporter.Summary(
            transactions: newEntries.count,
            accounts: newAccounts.count,
            categories: newCategories.count,
            recurringRules: newRules.count,
            budgets: newBudgets.count
        )
    }

    func apply(_ tx: LedgerTransaction) throws {
        let text = LedgerDateCoding.string(from:)
        for c in newCategories {
            try tx.execute(
                """
                INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system, sort_index,
                    is_archived, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)
                """,
                [c.id.ledgerText, tx.household, c.name, c.kind, c.symbol, c.color, c.sortIndex,
                 c.isArchived.ledgerFlag, text(c.createdAt), text(c.createdAt)]
            )
        }
        for a in newAccounts {
            try tx.execute(
                """
                INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                    symbol_name, color_hex, sort_index, is_archived, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [a.id.ledgerText, tx.household, a.name, a.kind, a.openingBalance, a.currency, a.symbol, a.color,
                 a.sortIndex, a.isArchived.ledgerFlag, text(a.createdAt), text(a.createdAt)]
            )
        }
        for r in newRules {
            try tx.execute(
                """
                INSERT INTO recurring_rules (id, household_id, name, amount_minor_units, kind, cadence, anchor_date,
                    occurrence_index, next_due_date, end_date, is_active, auto_post, note, account_id, category_id,
                    created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [r.id.ledgerText, tx.household, r.name, r.amount, r.kind, r.cadence, text(r.anchor),
                 r.occurrenceIndex, text(r.nextDue), r.end.map(text), r.isActive.ledgerFlag, r.autoPost.ledgerFlag,
                 r.note, mapped(r.accountID, accountIDs), mapped(r.categoryID, categoryIDs),
                 text(r.createdAt), text(r.createdAt)]
            )
        }
        let knownRules = Set(legacy.rules.map(\.id))
        for e in newEntries {
            try tx.execute(
                """
                INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee,
                    currency_code, origin_rule_id, occurrence_key, account_id, category_id, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [e.id.ledgerText, tx.household, e.amount, e.kind, text(e.date), e.note, e.payee, e.currency,
                 e.originRuleID.flatMap { knownRules.contains($0) ? $0.ledgerText : nil }, e.occurrenceKey,
                 mapped(e.accountID, accountIDs), mapped(e.categoryID, categoryIDs),
                 text(e.createdAt), text(e.updatedAt)]
            )
        }
        for b in newBudgets {
            try tx.execute(
                """
                INSERT INTO budgets (id, household_id, name, start_year, start_month, end_year, end_month,
                    repeats_monthly, total_limit_minor_units, color_hex, is_active, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [b.id.ledgerText, tx.household, b.name, b.startYear, b.startMonth, b.endYear, b.endMonth,
                 b.repeatsMonthly.ledgerFlag, b.totalLimit, b.color, b.isActive.ledgerFlag,
                 text(b.createdAt), text(b.createdAt)]
            )
        }
        for l in newLimits {
            guard let budget = l.budgetID else { continue }
            try tx.execute(
                """
                INSERT INTO budget_limits (id, household_id, budget_id, category_id, limit_minor_units, sort_index)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                [l.id.ledgerText, tx.household, budget.ledgerText, mapped(l.categoryID, categoryIDs),
                 l.limit, l.sortIndex]
            )
        }
    }

    private func mapped(_ id: UUID?, _ table: [UUID: UUID]) -> String? {
        id.flatMap { table[$0] }?.ledgerText
    }

    private static func existing(_ table: String, _ tx: LedgerTransaction) throws -> Set<String> {
        Set(try tx.ids("SELECT id FROM \(table) WHERE household_id = ?", [tx.household]))
    }
}
