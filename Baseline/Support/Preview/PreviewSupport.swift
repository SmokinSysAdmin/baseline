import Foundation
import SwiftData

/// Everything a `#Preview` needs: an in-memory store with a little plausible
/// data in it, and the app-level objects wired to that store.
///
/// ## Why this is app-target code and not test code
/// Previews are compiled as part of the app target and cannot see the test
/// target, so a preview fixture has to live here. Keeping one fixture — rather
/// than a per-file scattering of ad-hoc sample values — is also what makes
/// previews comparable: every screen shows the same two accounts and the same
/// handful of transactions, so a layout that looks wrong looks wrong for a
/// reason.
///
/// ## Why it is in-memory, always
/// Through `ModelContainerFactory.makeInMemoryContainer()`, so a canvas refresh
/// can never seed, mutate or corrupt the developer's real store, and each process
/// starts from the same known rows.
///
/// ## A note on `preconditionFailure` in ``container``
/// The factory's in-memory path throws, and this type deliberately does not
/// propagate that: `PreviewSupport.container` is non-optional so previews can use
/// it in one line. Making it optional would put an unwrap in every `#Preview` in
/// the app, and the shortest unwrap anybody reaches for is `!` — a force-unwrap
/// the house rules ban, spread across dozens of files, instead of one documented
/// failure in scaffolding. If SwiftData cannot build a memory-backed store there
/// is nothing for a canvas to draw anyway, and the message below says exactly
/// what happened. **Nothing in the app's launch path touches this type**; it uses
/// `ModelContainerFactory.makeResilientContainer()`, which never crashes.
@MainActor
enum PreviewSupport {

    // MARK: - Stable identifiers

    /// Fixed ids so a preview can construct a route (`\.transactionDetail(id)`)
    /// that actually resolves against the sample data.
    ///
    /// Generated once per process rather than parsed from string literals, which
    /// would mean an optional `UUID(uuidString:)` to unwrap for no benefit.
    static let everydayAccountID = UUID()
    static let cardAccountID = UUID()
    static let groceriesCategoryID = UUID()
    static let transportCategoryID = UUID()
    static let salaryCategoryID = UUID()
    static let sampleTransactionID = UUID()

    // MARK: - Objects

    /// Preferences that live only for the lifetime of the preview.
    static let settings: any SettingsStore = InMemorySettingsStore()

    /// An in-memory container holding the sample rows.
    static let container: ModelContainer = makeSeededContainer()

    /// A stand-in for Face ID that never puts a real system sheet on screen.
    ///
    /// `StubAuthenticator` reports Face ID as available and succeeds, so a preview
    /// of a locked screen can be driven without a device.
    ///
    /// ## Why this is a shared constant rather than two `StubAuthenticator()` calls
    /// The app builds one authenticator and hands it to both ``AppEnvironment`` and
    /// ``AppLockController`` (see `BaselineApp.init`), and the preview fixture has to
    /// match or it stops being a fixture of this app. ``PrivacySettingsView`` reads
    /// availability through the environment's authenticator and arms the lock through
    /// the controller's: with two stubs, a preview could show an enabled toggle over a
    /// controller whose own authenticator says the device cannot verify anybody —
    /// an incoherent screen that exists nowhere but the canvas.
    static let authenticator: any BiometricAuthenticating = StubAuthenticator()

    /// The assembled dependencies, built on ``container``'s main context.
    static let environment = AppEnvironment(
        context: container.mainContext,
        settings: settings,
        authenticator: authenticator
    )

    /// A router at its default position: Home, nothing pushed.
    static let router = AppRouter()

    /// A lock controller wired to the same stub ``environment`` holds.
    static let lockController = AppLockController(
        authenticator: authenticator,
        settings: settings
    )

    // MARK: - Container

    private static func makeSeededContainer() -> ModelContainer {
        do {
            let container = try ModelContainerFactory.makeInMemoryContainer()
            insertSampleData(into: container.mainContext)
            return container
        } catch {
            preconditionFailure(
                "PreviewSupport could not build an in-memory container: \(error). "
                + "This type is preview and test scaffolding only; the app's launch "
                + "path uses ModelContainerFactory.makeResilientContainer()."
            )
        }
    }

    /// Inserts two accounts, three categories and six transactions.
    ///
    /// Deliberately small. A fixture large enough to exercise scrolling would also
    /// be large enough to make a canvas slow and a diff unreadable; six rows is
    /// enough to show grouping, both transaction directions, and an account with
    /// and without a card.
    ///
    /// Every row is inserted **before** its relationships are assigned, because a
    /// relationship established between objects that are not yet in the same
    /// context can trap — the same rule the repository layer follows.
    private static func insertSampleData(into context: ModelContext) {
        let everyday = AccountRecord(
            id: everydayAccountID,
            name: "Everyday",
            kindRaw: AccountKind.cash.rawValue,
            openingBalanceMinorUnits: 248_000,
            symbolName: "banknote.fill",
            sortIndex: 0
        )
        let card = AccountRecord(
            id: cardAccountID,
            name: "Visa",
            kindRaw: AccountKind.card.rawValue,
            openingBalanceMinorUnits: -32_450,
            symbolName: "creditcard.fill",
            sortIndex: 1
        )
        context.insert(everyday)
        context.insert(card)

        let groceries = CategoryRecord(
            id: groceriesCategoryID,
            name: "Groceries",
            symbolName: "cart.fill",
            kindRaw: CategoryKind.expense.rawValue,
            sortIndex: 0
        )
        let transport = CategoryRecord(
            id: transportCategoryID,
            name: "Transport",
            symbolName: "bus",
            kindRaw: CategoryKind.expense.rawValue,
            sortIndex: 1
        )
        let salary = CategoryRecord(
            id: salaryCategoryID,
            name: "Salary",
            symbolName: "briefcase.fill",
            kindRaw: CategoryKind.income.rawValue,
            sortIndex: 2
        )
        context.insert(groceries)
        context.insert(transport)
        context.insert(salary)

        let calendar = Calendar.baselineUTC
        let today = calendar.normalizedDayStart(for: Date())

        insert(
            into: context,
            id: sampleTransactionID,
            payee: "Corner Market",
            minorUnits: 4_285,
            kind: .expense,
            daysAgo: 0,
            account: everyday,
            category: groceries,
            calendar: calendar,
            today: today
        )
        insert(
            into: context,
            payee: "Transit pass",
            minorUnits: 9_900,
            kind: .expense,
            daysAgo: 1,
            account: card,
            category: transport,
            calendar: calendar,
            today: today
        )
        insert(
            into: context,
            payee: "Bakery",
            minorUnits: 1_240,
            kind: .expense,
            daysAgo: 1,
            account: everyday,
            category: groceries,
            calendar: calendar,
            today: today
        )
        insert(
            into: context,
            payee: "Wholesale run",
            minorUnits: 18_640,
            kind: .expense,
            daysAgo: 4,
            account: card,
            category: groceries,
            calendar: calendar,
            today: today
        )
        insert(
            into: context,
            payee: "Monthly pay",
            minorUnits: 412_000,
            kind: .income,
            daysAgo: 6,
            account: everyday,
            category: salary,
            calendar: calendar,
            today: today
        )
        insert(
            into: context,
            payee: "Rideshare",
            minorUnits: 2_150,
            kind: .expense,
            daysAgo: 9,
            account: card,
            category: transport,
            calendar: calendar,
            today: today
        )

        // Logged rather than thrown: a preview has no user to tell and no retry to
        // offer, and `saveOrLog` reports the failure through `print` in DEBUG,
        // which is exactly where a broken fixture needs to show up.
        context.saveOrLog(operation: "insert preview sample data")
    }

    /// One transaction row. Magnitude only — direction lives in `kind`, never in
    /// the sign, which is the rule the whole money layer is built on.
    private static func insert(
        into context: ModelContext,
        id: UUID = UUID(),
        payee: String,
        minorUnits: Int,
        kind: TransactionKind,
        daysAgo: Int,
        account: AccountRecord,
        category: CategoryRecord,
        calendar: Calendar,
        today: Date
    ) {
        let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
        let record = TransactionRecord(
            id: id,
            amountMinorUnits: abs(minorUnits),
            kindRaw: kind.rawValue,
            date: date,
            payee: payee,
            currencyCode: account.currencyCode
        )
        context.insert(record)
        record.account = account
        record.category = category
    }
}
