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
/// ## What it never does
/// It never deletes or changes the old store. The file stays on the phone, out of
/// the backup as before, so nothing is lost if the import is interrupted or turns
/// out to be wrong.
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

    init(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        self.defaults = defaults
        self.fileManager = fileManager
    }

    static let decidedKey = "baseline.legacyImport.decided"

    /// Whether the user has already imported or declined.
    var isDecided: Bool { defaults.bool(forKey: Self.decidedKey) }

    func markDecided() { defaults.set(true, forKey: Self.decidedKey) }

    /// How much the old store holds that the household does not, or `nil` when
    /// there is no old store or nothing left to bring over.
    func pendingSummary(for writer: LedgerWriter) async -> Summary? {
        guard !isDecided, let container = openLegacyStore() else { return nil }
        do {
            let snapshot = try LegacySnapshot(context: container.mainContext)
            let summary = try await writer.write("preview legacy import") { tx in
                try LegacyImportPlan(legacy: snapshot, tx: tx).summary
            }
            return summary.isEmpty ? nil : summary
        } catch {
            Self.logger.error("Reading the old ledger failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Copies the old ledger into the household in one transaction.
    func importAll(into writer: LedgerWriter) async throws -> Summary {
        guard let container = openLegacyStore() else { return Summary() }
        let snapshot = try LegacySnapshot(context: container.mainContext)
        let summary = try await writer.write("import legacy ledger") { tx in
            let plan = try LegacyImportPlan(legacy: snapshot, tx: tx)
            try plan.apply(tx)
            return plan.summary
        }
        markDecided()
        return summary
    }

    // MARK: - Private

    /// Opens the pre-sync store only if its file already exists; never creates one.
    private func openLegacyStore() -> ModelContainer? {
        guard
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
            fileManager.fileExists(
                atPath: support
                    .appendingPathComponent(StoreLocation.directoryName, isDirectory: true)
                    .appendingPathComponent(StoreLocation.storeFileName)
                    .path
            )
        else { return nil }
        do {
            return try ModelContainerFactory.makePersistentContainer()
        } catch {
            Self.logger.error("Opening the old ledger failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
