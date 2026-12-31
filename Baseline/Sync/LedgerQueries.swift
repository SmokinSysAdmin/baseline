import Foundation
import PowerSync

/// The read side of the local ledger: one SQL query per screen-facing list, and
/// the code that turns each row into the domain snapshot the screens already use.
///
/// Every query is scoped to one household. Ordering is done in Swift, not SQL,
/// because dates arrive in two text formats (written here, and streamed down
/// from Postgres) that do not sort the same way as text.
enum LedgerQueries {

    // MARK: - Accounts

    static let accountsSQL = """
        SELECT id, name, kind, opening_balance_minor_units, currency_code,
               symbol_name, color_hex, sort_index, is_archived
        FROM accounts WHERE household_id = ?
        """

    @Sendable
    static func account(_ row: SqlCursor) throws -> AccountSnapshot {
        AccountSnapshot(
            id: try row.uuid("id"),
            name: try row.getString(name: "name"),
            kind: AccountKind(rawValue: try row.getString(name: "kind")) ?? .cash,
            openingBalance: Money(minorUnits: try row.getInt(name: "opening_balance_minor_units")),
            currencyCode: try row.getString(name: "currency_code"),
            symbolName: try row.getString(name: "symbol_name"),
            colorHex: try row.getString(name: "color_hex"),
            sortIndex: try row.getInt(name: "sort_index"),
            isArchived: try row.flag("is_archived")
        )
    }

    // MARK: - Categories

    static let categoriesSQL = """
        SELECT id, name, kind, symbol_name, color_hex, is_system, sort_index, is_archived
        FROM categories WHERE household_id = ?
        """

    @Sendable
    static func category(_ row: SqlCursor) throws -> CategorySnapshot {
        CategorySnapshot(
            id: try row.uuid("id"),
            name: try row.getString(name: "name"),
            kind: CategoryKind(rawValue: try row.getString(name: "kind")) ?? .expense,
            symbolName: try row.getString(name: "symbol_name"),
            colorHex: try row.getString(name: "color_hex"),
            isSystem: try row.flag("is_system"),
            sortIndex: try row.getInt(name: "sort_index"),
            isArchived: try row.flag("is_archived")
        )
    }

    // MARK: - Transactions

    /// What a transfer shows where a category would be.
    static let transferName = "Transfer"
    static let transferSymbolName = "arrow.left.arrow.right"

    /// Joined so each row carries its account and category names, which is
    /// what every list in the app displays.
    static let transactionsSQL = """
        SELECT t.id, t.amount_minor_units, t.kind, t.date, t.note, t.payee,
               t.currency_code, t.origin_rule_id, t.account_id, t.category_id, t.is_reconciled,
               a.name AS account_name,
               c.name AS category_name, c.symbol_name AS category_symbol_name,
               c.color_hex AS category_color_hex
        FROM transactions t
        LEFT JOIN accounts a ON a.id = t.account_id
        LEFT JOIN categories c ON c.id = t.category_id
        WHERE t.household_id = ?
        """

    @Sendable
    static func transaction(_ row: SqlCursor) throws -> TransactionSnapshot {
        let kind = TransactionKind(rawValue: try row.getString(name: "kind")) ?? .expense
        // A transfer has no category by design; label it as what it is rather
        // than as "Uncategorized", which would read as something to fix.
        let uncategorized = kind.isTransfer
            ? (name: transferName, symbol: transferSymbolName, color: CategoryMapper.uncategorizedColorHex)
            : (name: CategoryMapper.uncategorizedName, symbol: CategoryMapper.uncategorizedSymbolName,
               color: CategoryMapper.uncategorizedColorHex)
        return TransactionSnapshot(
            id: try row.uuid("id"),
            amount: Money(minorUnits: try row.getInt(name: "amount_minor_units")),
            kind: kind,
            date: try row.date("date"),
            note: try row.getStringOptional(name: "note") ?? "",
            payee: try row.getStringOptional(name: "payee") ?? "",
            accountID: try row.optionalUUID("account_id"),
            accountName: try row.getStringOptional(name: "account_name") ?? AccountMapper.unassignedAccountName,
            categoryID: try row.optionalUUID("category_id"),
            categoryName: try row.getStringOptional(name: "category_name") ?? uncategorized.name,
            categorySymbolName: try row.getStringOptional(name: "category_symbol_name") ?? uncategorized.symbol,
            categoryColorHex: try row.getStringOptional(name: "category_color_hex") ?? uncategorized.color,
            currencyCode: try row.getString(name: "currency_code"),
            originRuleID: try row.optionalUUID("origin_rule_id"),
            // NULL only for a row written before the column existed, which the
            // server's default made reconciled.
            isReconciled: (try row.getIntOptional(name: "is_reconciled") ?? 1) != 0
        )
    }

    // MARK: - Envelopes

    static let envelopeEntriesSQL = """
        SELECT id, category_id, kind, amount_minor_units, as_of, move_id, note, occurred_at
        FROM envelope_entries WHERE household_id = ?
        """

    @Sendable
    static func envelopeEntry(_ row: SqlCursor) throws -> EnvelopeEntrySnapshot {
        let kindText = try row.getString(name: "kind")
        guard let kind = EnvelopeEntrySnapshot.Kind(rawValue: kindText) else {
            throw LedgerRowError(column: "kind", value: kindText)
        }
        return EnvelopeEntrySnapshot(
            id: try row.uuid("id"),
            categoryID: try row.uuid("category_id"),
            kind: kind,
            amountMinorUnits: try row.getInt(name: "amount_minor_units"),
            // Postgres `date`, streamed as `yyyy-MM-dd`; anything longer is cut to its day.
            asOf: try row.getStringOptional(name: "as_of").map { String($0.prefix(10)) },
            moveID: try row.optionalUUID("move_id"),
            note: try row.getStringOptional(name: "note") ?? "",
            occurredAt: try row.date("occurred_at")
        )
    }

    // MARK: - Recurring rules

    static let recurringRulesSQL = """
        SELECT id, name, amount_minor_units, kind, cadence, anchor_date, occurrence_index,
               next_due_date, end_date, is_active, auto_post, note, account_id, category_id
        FROM recurring_rules WHERE household_id = ?
        """

    /// The rule plus its stored next due date, which the snapshot does not
    /// carry but the lists sort by.
    struct RuleRow: Sendable {
        let rule: RecurringRuleSnapshot
        let nextDueDate: Date
    }

    @Sendable
    static func recurringRule(_ row: SqlCursor) throws -> RuleRow {
        let rule = RecurringRuleSnapshot(
            id: try row.uuid("id"),
            name: try row.getString(name: "name"),
            amount: Money(minorUnits: try row.getInt(name: "amount_minor_units")),
            kind: TransactionKind(rawValue: try row.getString(name: "kind")) ?? .expense,
            cadence: RecurrenceCadence(rawValue: try row.getString(name: "cadence")) ?? .monthly,
            anchorDate: try row.date("anchor_date"),
            occurrenceIndex: try row.getInt(name: "occurrence_index"),
            endDate: try row.optionalDate("end_date"),
            isActive: try row.flag("is_active"),
            autoPost: try row.flag("auto_post"),
            note: try row.getStringOptional(name: "note") ?? "",
            accountID: try row.optionalUUID("account_id"),
            categoryID: try row.optionalUUID("category_id")
        )
        return RuleRow(rule: rule, nextDueDate: try row.date("next_due_date"))
    }

    // MARK: - Budgets

    static let budgetsSQL = """
        SELECT id, name, start_year, start_month, end_year, end_month, repeats_monthly,
               total_limit_minor_units, color_hex, is_active, created_at
        FROM budgets WHERE household_id = ?
        """

    /// A budget without its limits, plus the creation time the list sorts by.
    struct BudgetRow: Sendable {
        let id: UUID
        let name: String
        let startMonth: MonthKey
        let endMonth: MonthKey?
        let repeatsMonthly: Bool
        let totalLimit: Money?
        let colorHex: String
        let isActive: Bool
        let createdAt: Date
    }

    @Sendable
    static func budget(_ row: SqlCursor) throws -> BudgetRow {
        let endYear = try row.getIntOptional(name: "end_year")
        let endMonth = try row.getIntOptional(name: "end_month")
        return BudgetRow(
            id: try row.uuid("id"),
            name: try row.getString(name: "name"),
            startMonth: MonthKey(year: try row.getInt(name: "start_year"), month: try row.getInt(name: "start_month")),
            endMonth: endYear.flatMap { year in endMonth.map { MonthKey(year: year, month: $0) } },
            repeatsMonthly: try row.flag("repeats_monthly"),
            totalLimit: try row.getIntOptional(name: "total_limit_minor_units").map(Money.init(minorUnits:)),
            colorHex: try row.getString(name: "color_hex"),
            isActive: try row.flag("is_active"),
            createdAt: try row.optionalDate("created_at") ?? .distantPast
        )
    }

    static let budgetLimitsSQL = """
        SELECT l.id, l.budget_id, l.category_id, l.limit_minor_units, l.sort_index,
               c.name AS category_name, c.symbol_name AS category_symbol_name,
               c.color_hex AS category_color_hex
        FROM budget_limits l
        LEFT JOIN categories c ON c.id = l.category_id
        WHERE l.household_id = ?
        """

    struct LimitRow: Sendable {
        let budgetID: UUID
        let limit: BudgetLimitSnapshot
    }

    @Sendable
    static func budgetLimit(_ row: SqlCursor) throws -> LimitRow {
        LimitRow(
            budgetID: try row.uuid("budget_id"),
            limit: BudgetLimitSnapshot(
                id: try row.uuid("id"),
                limit: Money(minorUnits: try row.getInt(name: "limit_minor_units")),
                categoryID: try row.optionalUUID("category_id"),
                categoryName: try row.getStringOptional(name: "category_name") ?? CategoryMapper.uncategorizedName,
                categorySymbolName: try row.getStringOptional(name: "category_symbol_name")
                    ?? CategoryMapper.uncategorizedSymbolName,
                categoryColorHex: try row.getStringOptional(name: "category_color_hex")
                    ?? CategoryMapper.uncategorizedColorHex,
                sortIndex: try row.getInt(name: "sort_index")
            )
        )
    }

    /// Joins budgets to their limits, in the order the budget list shows them.
    static func assembleBudgets(_ budgets: [BudgetRow], limits: [LimitRow]) -> [BudgetSnapshot] {
        let limitsByBudget = Dictionary(grouping: limits, by: \.budgetID)
        return budgets
            .sorted { $0.createdAt > $1.createdAt }
            .map { row in
                BudgetSnapshot(
                    id: row.id,
                    name: row.name,
                    startMonth: row.startMonth,
                    endMonth: row.endMonth,
                    repeatsMonthly: row.repeatsMonthly,
                    totalLimit: row.totalLimit,
                    colorHex: row.colorHex,
                    isActive: row.isActive,
                    limits: (limitsByBudget[row.id] ?? [])
                        .map(\.limit)
                        .sorted { $0.sortIndex < $1.sortIndex }
                )
            }
    }

    // MARK: - Households

    static let householdsSQL = "SELECT id, name, created_by FROM households"

    @Sendable
    static func household(_ row: SqlCursor) throws -> HouseholdSnapshot {
        HouseholdSnapshot(
            id: try row.uuid("id"),
            name: try row.getString(name: "name"),
            createdBy: try row.optionalUUID("created_by")
        )
    }
}

/// The household a signed-in user's ledger belongs to.
struct HouseholdSnapshot: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let name: String
    /// Who set the household up; used to decide who sees owner-only actions.
    /// The server enforces ownership itself, so this only hides buttons.
    let createdBy: UUID?
}

/// A row the local database holds that the app cannot read. Never expected:
/// it means the schema and the code disagree.
struct LedgerRowError: Error, CustomStringConvertible {
    let column: String
    let value: String?

    var description: String {
        "Unreadable value \(value.map { "'\($0)'" } ?? "NULL") in column \(column)"
    }
}

extension SqlCursor {

    func uuid(_ column: String) throws -> UUID {
        let text = try getString(name: column)
        guard let id = UUID(uuidString: text) else { throw LedgerRowError(column: column, value: text) }
        return id
    }

    func optionalUUID(_ column: String) throws -> UUID? {
        guard let text = try getStringOptional(name: column), !text.isEmpty else { return nil }
        guard let id = UUID(uuidString: text) else { throw LedgerRowError(column: column, value: text) }
        return id
    }

    func date(_ column: String) throws -> Date {
        let text = try getString(name: column)
        guard let date = LedgerDateCoding.date(from: text) else { throw LedgerRowError(column: column, value: text) }
        return date
    }

    func optionalDate(_ column: String) throws -> Date? {
        guard let text = try getStringOptional(name: column), !text.isEmpty else { return nil }
        guard let date = LedgerDateCoding.date(from: text) else { throw LedgerRowError(column: column, value: text) }
        return date
    }

    /// A 0/1 integer column. NULL reads as `false`.
    func flag(_ column: String) throws -> Bool {
        (try getIntOptional(name: column) ?? 0) != 0
    }
}
