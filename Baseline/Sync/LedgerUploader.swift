import Foundation
import PowerSync
import Supabase

/// Sends queued local changes to Supabase, one PowerSync transaction at a time.
///
/// ## When the server says no
/// Network trouble and server outages are retried: the error is rethrown and
/// PowerSync tries again later, with the change still queued. A change the
/// server *refuses* (a security rule, a constraint) would be refused forever,
/// and left in the queue it would block every change behind it. That change is
/// moved to the local `upload_rejections` table instead and the queue carries
/// on. PowerSync's own example simply discards it; for a family's money, a
/// refused edit is kept and shown in the app, never silently lost.
///
/// A missing parent row (23503) is retried a few times first: with several
/// phones syncing, the account an entry points at can arrive a moment later.
struct LedgerUploader: Sendable {

    let client: SupabaseClient
    private let attempts = AttemptCounter()

    /// How often a missing-parent refusal is retried before it is recorded.
    static let parentRetryLimit = 5

    init(client: SupabaseClient) {
        self.client = client
    }

    func uploadNext(from database: any PowerSyncDatabaseProtocol) async throws {
        guard let transaction = try await database.getNextCrudTransaction() else { return }
        for entry in transaction.crud {
            let operation = UploadOperation(entry: entry)
            do {
                try await send(operation)
            } catch let error as PostgrestError where UploadOperation.isPermanent(code: error.code) {
                if error.code == "23503", attempts.increment(entry.clientId) < Self.parentRetryLimit {
                    throw error
                }
                try await record(operation, error: error, in: database)
            }
        }
        try await transaction.complete()
    }

    private func send(_ operation: UploadOperation) async throws {
        let table = client.from(operation.table)
        switch operation.kind {
        case .upsert:
            // A PUT is an insert. If the row already exists (another phone
            // posted the same recurring bill) its current values win; edits
            // arrive as PATCH and are applied below.
            try await table.upsert(operation.values, ignoreDuplicates: true).execute()
        case .update:
            try await table.update(operation.values).eq("id", value: operation.rowID).execute()
        case .delete:
            try await table.delete().eq("id", value: operation.rowID).execute()
        }
    }

    private func record(_ operation: UploadOperation, error: PostgrestError, in database: any PowerSyncDatabaseProtocol) async throws {
        let data = (try? JSONEncoder().encode(operation.values)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try await database.execute(
            sql: """
                INSERT INTO upload_rejections (id, table_name, operation, row_id, data, error, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
            parameters: [UUID().ledgerText, operation.table, operation.kind.rawValue, operation.rowID, data,
                         "\(error.code ?? "?"): \(error.message)", LedgerDateCoding.string(from: Date())]
        )
    }
}

/// Counts upload attempts per queued change, across retries.
private final class AttemptCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [Int64: Int] = [:]

    /// Records one more attempt and returns how many there have been.
    func increment(_ id: Int64) -> Int {
        lock.withLock {
            counts[id, default: 0] += 1
            return counts[id] ?? 0
        }
    }
}

/// One queued change, in the form PostgREST takes it.
struct UploadOperation: Equatable, Sendable {

    enum Kind: String, Sendable {
        case upsert, update, delete
    }

    let kind: Kind
    let table: String
    let rowID: String
    /// Column values as text. Postgres reads text into every column type the
    /// ledger uses, including the 0/1 booleans SQLite stores.
    let values: [String: String?]

    init(kind: Kind, table: String, rowID: String, values: [String: String?]) {
        self.kind = kind
        self.table = table
        self.rowID = rowID
        self.values = values
    }

    init(entry: CrudEntry) {
        switch entry.op {
        case .put:
            var values = entry.opData ?? [:]
            values["id"] = entry.id
            self.init(kind: .upsert, table: entry.table, rowID: entry.id, values: values)
        case .patch:
            self.init(kind: .update, table: entry.table, rowID: entry.id, values: entry.opData ?? [:])
        case .delete:
            self.init(kind: .delete, table: entry.table, rowID: entry.id, values: [:])
        }
    }

    /// Postgres error codes that no retry can fix: data exceptions (22),
    /// integrity violations (23) and permission denied, which is how Row Level
    /// Security refuses a row (42501).
    static func isPermanent(code: String?) -> Bool {
        guard let code else { return false }
        return code.hasPrefix("22") || code.hasPrefix("23") || code == "42501"
    }
}
