import CryptoKit
import Foundation
import PowerSync

/// Shared plumbing for the ledger's write services.
///
/// Every write runs inside one PowerSync write transaction, so a multi-row
/// change (deleting an account and moving its transactions) lands locally all
/// at once and is queued for upload as one unit. The transaction's callback is
/// synchronous, which lets each service keep the same read-check-write shape
/// the SwiftData services had.
struct LedgerWriter: Sendable {

    let database: any PowerSyncDatabaseProtocol
    let householdID: UUID
    var gate = LedgerGate()

    /// Runs `body` in a write transaction. A ``ServiceError`` thrown by `body`
    /// rolls the transaction back and reaches the caller unchanged, however
    /// PowerSync wraps it on the way out; anything else is a failed save.
    func write<Value: Sendable>(
        _ operation: String,
        _ body: @escaping @Sendable (LedgerTransaction) throws -> Value
    ) async throws -> Value {
        guard gate.isOpen else {
            throw ServiceError.refused(reason: "You've signed out, so this change wasn't saved.")
        }
        let household = householdID.ledgerText
        let refusal = ServiceErrorBox()
        do {
            return try await database.writeTransaction { connection in
                do {
                    return try body(LedgerTransaction(connection: connection, household: household))
                } catch let error as ServiceError {
                    refusal.error = error
                    throw error
                }
            }
        } catch {
            if let refused = refusal.error { throw refused }
            throw ServiceError.saveFailed(operation: operation, underlying: error)
        }
    }
}

/// Carries a ``ServiceError`` out of the transaction callback.
private final class ServiceErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ServiceError?

    var error: ServiceError? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// One write transaction, already scoped to the household.
struct LedgerTransaction {

    let connection: any ConnectionContext
    let household: String

    func execute(_ sql: String, _ parameters: [Sendable?]) throws {
        try connection.execute(sql: sql, parameters: parameters)
    }

    /// Throws ``ServiceError/notFound(entity:id:)`` unless `table` has a row
    /// with `id` in this household.
    func requireRow(_ table: String, _ id: UUID, entity: String) throws {
        let found = try connection.getOptional(
            sql: "SELECT 1 FROM \(table) WHERE id = ? AND household_id = ?",
            parameters: [id.ledgerText, household]
        ) { _ in true }
        guard found == true else { throw ServiceError.notFound(entity: entity, id: id) }
    }

    /// The currency of an account in this household, or `notFound`.
    func accountCurrency(_ id: UUID) throws -> String {
        let code = try connection.getOptional(
            sql: "SELECT currency_code FROM accounts WHERE id = ? AND household_id = ?",
            parameters: [id.ledgerText, household]
        ) { row in try row.getString(index: 0) }
        guard let code else { throw ServiceError.notFound(entity: "Account", id: id) }
        return code
    }

    func ids(_ sql: String, _ parameters: [Sendable?]) throws -> [String] {
        try connection.getAll(sql: sql, parameters: parameters) { row in try row.getString(index: 0) }
    }
}

enum LedgerIDs {

    /// The id of the transaction that posts one occurrence of a recurring rule.
    ///
    /// Derived, not random: two family phones that are both offline when a bill
    /// falls due each post it, and because both derive the same id from the
    /// same household and occurrence, the uploads are one row rather than two.
    /// A name-based UUID (version 5, SHA-1) per RFC 9562.
    static func postedOccurrence(household: UUID, occurrenceKey: String) -> UUID {
        var bytes = Array(namespace)
        bytes += Array("\(household.ledgerText)|\(occurrenceKey)".utf8)
        var hash = Array(Insecure.SHA1.hash(data: bytes).prefix(16))
        hash[6] = (hash[6] & 0x0F) | 0x50
        hash[8] = (hash[8] & 0x3F) | 0x80
        return UUID(uuid: (
            hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
            hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]
        ))
    }

    /// Fixed for this app; changing it would re-post every past occurrence.
    private static let namespace: [UInt8] = {
        let id = UUID(uuidString: "6C1B2D84-3E0F-4A57-9B21-5F8E7A0C9D13")!.uuid
        return [id.0, id.1, id.2, id.3, id.4, id.5, id.6, id.7,
                id.8, id.9, id.10, id.11, id.12, id.13, id.14, id.15]
    }()
}

extension Bool {
    /// How booleans are stored in the local database.
    var ledgerFlag: Int { self ? 1 : 0 }
}
