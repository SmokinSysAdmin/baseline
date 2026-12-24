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

    /// Every envelope entry, unordered; ``EnvelopeCalculator`` orders them.
    private(set) var envelopeEntries: [EnvelopeEntrySnapshot] = []

    /// Newest first, each with its limits in order.
    private(set) var budgets: [BudgetSnapshot] = []

    /// The household this ledger belongs to, once it has synced down.
    private(set) var household: HouseholdSnapshot?

    /// Set when a watch query fails. The lists keep their last good contents.
    private(set) var failure: String?

    /// Changes the server refused for good, kept on this phone so they are
    /// never silently lost. See ``LedgerUploader``.
    private(set) var rejectedChanges: [RejectedChange] = []

    /// How many rows were left out because they could not be read. Never
    /// expected; it means the server sent something this version cannot parse.
    var unreadableRowCount: Int { unreadableRows.values.reduce(0, +) }

    private var unreadableRows: [String: Int] = [:]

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
            // The id breaks ties so entries on the same instant never swap places.
            store.transactions = rows.sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
        }
        watch(LedgerQueries.recurringRulesSQL, household, LedgerQueries.recurringRule) { store, rows in
            let sorted = rows.sorted {
                ($0.nextDueDate, $0.rule.id.uuidString) < ($1.nextDueDate, $1.rule.id.uuidString)
            }
            store.recurringRules = sorted.map(\.rule)
            store.nextDueDates = Dictionary(sorted.map { ($0.rule.id, $0.nextDueDate) }, uniquingKeysWith: { first, _ in first })
        }
        watch(LedgerQueries.budgetsSQL, household, LedgerQueries.budget) { store, rows in
            store.budgetRows = rows
            store.budgets = LedgerQueries.assembleBudgets(rows, limits: store.limitRows)
        }
        watch(LedgerQueries.envelopeEntriesSQL, household, LedgerQueries.envelopeEntry) { store, rows in
            store.envelopeEntries = rows
        }
        watch(RejectedChange.sql, nil, { try RejectedChange($0) }) { store, rows in
            store.rejectedChanges = rows.sorted { $0.createdAt > $1.createdAt }
        }
        watch(LedgerQueries.budgetLimitsSQL, household, LedgerQueries.budgetLimit) { store, rows in
            store.limitRows = rows
            store.budgets = LedgerQueries.assembleBudgets(store.budgetRows, limits: rows)
        }
    }

    /// Forgets the refused changes once the user has seen them.
    func clearRejectedChanges() async {
        _ = try? await database.execute(sql: "DELETE FROM upload_rejections", parameters: [])
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    // MARK: - Private

    /// Runs one watch query for the life of the store.
    ///
    /// A row the mapper cannot read is left out and counted rather than
    /// allowed to end the stream; one bad row must not freeze a whole list.
    private func watch<Row: Sendable>(
        _ sql: String,
        _ household: String?,
        _ mapper: @escaping @Sendable (SqlCursor) throws -> Row,
        apply: @escaping @MainActor (LedgerStore, [Row]) -> Void
    ) {
        let database = self.database
        let tolerant: @Sendable (SqlCursor) throws -> Row? = { cursor in try? mapper(cursor) }
        let task = Task { [weak self] in
            do {
                let stream = try database.watch(
                    options: WatchOptions(sql: sql, parameters: household.map { [$0] } ?? [], mapper: tolerant)
                )
                for try await rows in stream {
                    guard let self else { return }
                    let readable = rows.compactMap { $0 }
                    self.unreadableRows[sql] = rows.count - readable.count
                    apply(self, readable)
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

/// One change the server refused, as recorded by ``LedgerUploader``.
struct RejectedChange: Identifiable, Equatable, Sendable {
    let id: String
    let table: String
    let operation: String
    let reason: String
    let createdAt: Date

    static let sql = "SELECT id, table_name, operation, error, created_at FROM upload_rejections"

    init(_ row: SqlCursor) throws {
        id = try row.getString(name: "id")
        table = try row.getString(name: "table_name")
        operation = try row.getString(name: "operation")
        reason = try row.getStringOptional(name: "error") ?? ""
        createdAt = try row.optionalDate("created_at") ?? .distantPast
    }
}
