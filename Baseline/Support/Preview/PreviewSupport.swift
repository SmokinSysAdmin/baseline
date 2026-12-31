import Foundation
import PowerSync

/// Shared scaffolding for SwiftUI previews: an in-memory household ledger with a
/// little sample data, and the objects every screen expects in its environment.
///
/// The sample rows are written asynchronously, so a preview draws empty for a
/// moment and then fills in, the same way the real app does on first sync.
/// Nothing here touches the network; there is no signed-in session.
@MainActor
enum PreviewSupport {

    // MARK: - Stable identifiers

    static let householdID = UUID()
    static let everydayAccountID = UUID()
    static let cardAccountID = UUID()
    static let groceriesCategoryID = UUID()
    static let transportCategoryID = UUID()
    static let salaryCategoryID = UUID()
    static let sampleTransactionID = UUID()

    // MARK: - Objects

    static let settings: any SettingsStore = InMemorySettingsStore()
    static let authenticator: any BiometricAuthenticating = StubAuthenticator()

    static let ledger: LedgerContext = {
        let database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        let store = LedgerStore(database: database, householdID: householdID)
        let context = LedgerContext(database: database, householdID: householdID, userID: UUID(), store: store)
        Task {
            try? await insertSampleData(into: database)
            store.start()
        }
        return context
    }()

    static let environment = AppEnvironment(
        ledger: ledger,
        session: nil,
        settings: settings,
        authenticator: authenticator
    )

    static let router = AppRouter()

    static let lockController = AppLockController(
        authenticator: authenticator,
        settings: settings
    )

    // MARK: - Sample data

    private static func insertSampleData(into database: any PowerSyncDatabaseProtocol) async throws {
        let household = householdID.ledgerText
        for (id, name, kind, opening, symbol, sort) in [
            (everydayAccountID, "Everyday", "cash", 248_000, "banknote.fill", 0),
            (cardAccountID, "Visa", "card", -32_450, "creditcard.fill", 1),
        ] {
            try await database.execute(
                sql: """
                    INSERT INTO accounts (id, household_id, name, kind, opening_balance_minor_units, currency_code,
                                          symbol_name, color_hex, sort_index, is_archived)
                    VALUES (?, ?, ?, ?, ?, 'USD', ?, '#0F5257', ?, 0)
                    """,
                parameters: [id.ledgerText, household, name, kind, opening, symbol, sort]
            )
        }
        for (id, name, kind, symbol, sort) in [
            (groceriesCategoryID, "Groceries", "expense", "cart.fill", 0),
            (transportCategoryID, "Transport", "expense", "bus", 1),
            (salaryCategoryID, "Salary", "income", "briefcase.fill", 2),
        ] {
            try await database.execute(
                sql: """
                    INSERT INTO categories (id, household_id, name, kind, symbol_name, color_hex, is_system,
                                            sort_index, is_archived)
                    VALUES (?, ?, ?, ?, ?, '#1F6F78', 0, ?, 0)
                    """,
                parameters: [id.ledgerText, household, name, kind, symbol, sort]
            )
        }
        let calendar = Calendar.baselineUTC
        let today = calendar.normalizedDayStart(for: Date())
        let entries: [(UUID, String, Int, String, Int, UUID, UUID)] = [
            (sampleTransactionID, "Corner Market", 4_285, "expense", 0, everydayAccountID, groceriesCategoryID),
            (UUID(), "Transit pass", 9_900, "expense", 1, cardAccountID, transportCategoryID),
            (UUID(), "Bakery", 1_240, "expense", 1, everydayAccountID, groceriesCategoryID),
            (UUID(), "Wholesale run", 18_640, "expense", 4, cardAccountID, groceriesCategoryID),
            (UUID(), "Payroll", 320_000, "income", 6, everydayAccountID, salaryCategoryID),
        ]
        for (id, payee, amount, kind, daysAgo, account, category) in entries {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            try await database.execute(
                sql: """
                    INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee,
                                              currency_code, occurrence_key, account_id, category_id)
                    VALUES (?, ?, ?, ?, ?, '', ?, 'USD', '', ?, ?)
                    """,
                parameters: [id.ledgerText, household, amount, kind, LedgerDateCoding.string(from: date), payee,
                             account.ledgerText, category.ledgerText]
            )
        }
    }
}
