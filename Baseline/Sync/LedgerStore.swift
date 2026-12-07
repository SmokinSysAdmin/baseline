import Foundation
import Observation
import PowerSync

/// The household's whole ledger, in memory, always current.
///
/// Each list is fed by a PowerSync `watch` query, which re-runs whenever its
/// tables change — whether the change was made on this phone or arrived from
/// another family member's. Screens read these arrays instead of running their
/// own queries, so every screen sees the same data at the same moment.
///
/// Holding everything in memory is deliberate: a family ledger is thousands of
/// rows, not millions, and it lets the repositories answer synchronously.
@Observable
@MainActor
final class LedgerStore {

    /// Sorted by `sortIndex`, then name, as the account list shows them.
    private(set) var accounts: [AccountSnapshot] = []

    /// Sorted by `sortIndex`, then name.
    private(set) var categories: [CategorySnapshot] = []

    /// Newest first.
    private(set) var transactions: [TransactionSnapshot] = []

    /// Soonest next due date first.
    private(set) var recurringRules: [RecurringRuleSnapshot] = []

    /// Each rule's stored next due date, keyed by rule id.
    private(set) var nextDueDates: [UUID: Date] = [:]

    /// Newest first, each with its limits in order.
    private(set) var budgets: [BudgetSnapshot] = []

    /// The household this ledger belongs to, once it has synced down.
    private(set) var household: HouseholdSnapshot?

    /// Set when a watch query fails. The lists keep their last good contents.
    private(set) var failure: String?

    let householdID: UUID

    @ObservationIgnored private let database: any PowerSyncDatabaseProtocol
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var budgetRows: [LedgerQueries.BudgetRow] = []
    @ObservationIgnored private var limitRows: [LedgerQueries.LimitRow] = []

    init(database: any PowerSyncDatabaseProtocol, householdID: UUID) {
        self.database = database
        self.householdID = householdID
    }

    /// Starts the watch queries. Safe to call more than once.
    func start() {
        guard tasks.isEmpty else { return }
        let household = householdID.ledgerText

        watch(LedgerQueries.householdsSQL + " WHERE id = ?", household, LedgerQueries.household) { store, rows in
            store.household = rows.first
        }
        watch(LedgerQueries.accountsSQL, household, LedgerQueries.account) { store, rows in
            store.accounts = rows.sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
        }
        watch(LedgerQueries.categoriesSQL, household, LedgerQueries.category) { store, rows in
            store.categories = rows.sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
        }
        watch(LedgerQueries.transactionsSQL, household, LedgerQueries.transaction) { store, rows in
            store.transactions = rows.sorted { $0.date > $1.date }
        }
        watch(LedgerQueries.recurringRulesSQL, household, LedgerQueries.recurringRule) { store, rows in
            let sorted = rows.sorted { $0.nextDueDate < $1.nextDueDate }
            store.recurringRules = sorted.map(\.rule)
            store.nextDueDates = Dictionary(sorted.map { ($0.rule.id, $0.nextDueDate) }, uniquingKeysWith: { first, _ in first })
        }
        watch(LedgerQueries.budgetsSQL, household, LedgerQueries.budget) { store, rows in
            store.budgetRows = rows
            store.budgets = LedgerQueries.assembleBudgets(rows, limits: store.limitRows)
        }
        watch(LedgerQueries.budgetLimitsSQL, household, LedgerQueries.budgetLimit) { store, rows in
            store.limitRows = rows
            store.budgets = LedgerQueries.assembleBudgets(store.budgetRows, limits: rows)
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    // MARK: - Private

    private func watch<Row: Sendable>(
        _ sql: String,
        _ household: String,
        _ mapper: @escaping @Sendable (SqlCursor) throws -> Row,
        apply: @escaping @MainActor (LedgerStore, [Row]) -> Void
    ) {
        let database = self.database
        let task = Task { [weak self] in
            do {
                let stream = try database.watch(
                    options: WatchOptions(sql: sql, parameters: [household], mapper: mapper)
                )
                for try await rows in stream {
                    guard let self else { return }
                    apply(self, rows)
                }
            } catch is CancellationError {
                return
            } catch {
                self?.failure = String(describing: error)
            }
        }
        tasks.append(task)
    }
}

extension UUID {
    /// How ids are stored locally and in Postgres' text form: lowercase.
    var ledgerText: String { uuidString.lowercased() }
}
