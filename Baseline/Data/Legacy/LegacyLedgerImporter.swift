import Foundation
import os
import PowerSync
import SwiftData

/// Moves a ledger recorded before sync existed into the household, once.
///
/// ## What it does with the categories and accounts every install started with
/// Every install seeded the same starter categories and a Cash account, and so
/// does every new household. A legacy category or account with the same name and
/// kind as one already in the household is mapped onto it rather than copied, so
/// the household does not end up with two "Groceries". The legacy built-in
/// Uncategorized maps onto the household's own. Everything else is inserted with
/// its original id, which is what makes a second run harmless: rows that already
/// exist are skipped.
///
/// ## When the old store is removed
/// Only after a successful import, when every row is in the household's
/// database. Until then it is never changed, so nothing is lost if the import
/// is interrupted. Deleting it then means a later sign-in on this phone, by
/// anyone, cannot read the old ledger.
///
/// ## Whose decision it is
/// The import-or-not answer is remembered per signed-in user, so a different
/// family member signing in on this phone is not told it was already decided.
@MainActor
struct LegacyLedgerImporter {

    struct Summary: Equatable, Sendable {
        var transactions = 0
        var accounts = 0
        var categories = 0
        var recurringRules = 0
        var budgets = 0

        var isEmpty: Bool { transactions + accounts + categories + recurringRules + budgets == 0 }
    }

    private static let logger = Logger(subsystem: "com.unsecureconnection.baseline", category: "import")

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let decidedKey: String

    init(userID: UUID, defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        self.defaults = defaults
        self.fileManager = fileManager
        self.decidedKey = "baseline.legacyImport.decided.\(userID.ledgerText)"
    }

    /// Whether this user has already imported, declined, or had nothing to import.
    var isDecided: Bool { defaults.bool(forKey: decidedKey) }

    func markDecided() { defaults.set(true, forKey: decidedKey) }

    /// How much the old store holds that the household does not, or `nil` when
    /// there is no old store or nothing left to bring over.
    func pendingSummary(for writer: LedgerWriter) async -> Summary? {
        guard !isDecided else { return nil }
        guard let container = openLegacyStore() else {
            markDecided()
            return nil
        }
        do {
            let snapshot = try LegacySnapshot(context: container.mainContext)
            let summary = try await writer.write("preview legacy import") { tx -> LegacyLedgerImporter.Summary? in
                // The household's own categories have to be on the phone to
                // match against, or every starter category would be duplicated.
                guard try LegacyImportPlan.householdIsSynced(tx) else { return nil }
                return try LegacyImportPlan(legacy: snapshot, tx: tx).summary
            }
            guard let summary else { return nil }
            if summary.isEmpty { markDecided() }
            return summary.isEmpty ? nil : summary
        } catch {
            Self.logger.error("Reading the old ledger failed: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    /// Copies the old ledger into the household in one transaction.
    func importAll(into writer: LedgerWriter) async throws -> Summary {
        guard let container = openLegacyStore() else { return Summary() }
        let snapshot = try LegacySnapshot(context: container.mainContext)
        let summary = try await writer.write("import legacy ledger") { tx in
            guard try LegacyImportPlan.householdIsSynced(tx) else {
                throw ServiceError.refused(reason: "Your household hasn't finished syncing yet. Try again in a moment.")
            }
            let plan = try LegacyImportPlan(legacy: snapshot, tx: tx)
            try plan.apply(tx)
            return plan.summary
        }
        markDecided()
        removeLegacyStore()
        return summary
    }

    // MARK: - Private

    private var legacyDirectory: URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(StoreLocation.directoryName, isDirectory: true)
    }

    /// Opens the pre-sync store only if its file already exists; never creates one.
    private func openLegacyStore() -> ModelContainer? {
        guard
            let directory = legacyDirectory,
            fileManager.fileExists(atPath: directory.appendingPathComponent(StoreLocation.storeFileName).path)
        else { return nil }
        do {
            return try ModelContainerFactory.makePersistentContainer()
        } catch {
            Self.logger.error("Opening the old ledger failed: \(String(describing: error), privacy: .private)")
            return nil
        }
    }

    /// Deletes the old store's folder, sidecar files and all. Its contents are
    /// in the household now. A failure is logged and otherwise harmless.
    private func removeLegacyStore() {
        guard let directory = legacyDirectory else { return }
        do {
            try fileManager.removeItem(at: directory)
        } catch {
            Self.logger.error("Removing the old ledger failed: \(String(describing: error), privacy: .private)")
        }
    }
}
