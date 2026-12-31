import SwiftUI

/// The app's content root: the lock gate, then whichever of sign-in, household
/// setup or the ledger the session is ready for.
///
/// ## Why the lock gate wraps everything
/// A signed-out phone shows nothing private, but the gate is still outermost so
/// there is exactly one place that decides whether content may exist, and the
/// privacy cover behaves the same on every screen.
struct RootView: View {

    private let session: AppSession
    private let router: AppRouter
    private let lockController: AppLockController
    private let settings: any SettingsStore
    private let authenticator: any BiometricAuthenticating
    @State private var appearanceState: AppearanceState

    /// Dependencies are passed in rather than read from the environment, so a
    /// missing injection is a compile error instead of a runtime trap.
    init(
        session: AppSession,
        router: AppRouter,
        lockController: AppLockController,
        settings: any SettingsStore,
        authenticator: any BiometricAuthenticating
    ) {
        self.session = session
        self.router = router
        self.lockController = lockController
        self.settings = settings
        self.authenticator = authenticator
        _appearanceState = State(initialValue: AppearanceState(settings: settings))
    }

    var body: some View {
        AppLockGate(controller: lockController) {
            content
        }
        // Outside the gate so the lock screen itself is drawn in the user's
        // scheme. This is the only place the scheme is applied: an outer
        // `.preferredColorScheme` overrides inner ones, so a second copy lower
        // down would be ignored. `AppEnvironment` writes the same state.
        .preferredColorScheme(appearanceState.appearance.preferredColorScheme)
        .task {
            session.start()
            // Also called from `AppLockGate`'s own `.task`; `bootstrap()` is
            // re-entrant, and the gate cannot rely on its caller remembering it.
            await lockController.bootstrap()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .starting:
            ZStack {
                Palette.canvas.ignoresSafeArea()
                ProgressView()
            }
        case .signedOut:
            SignInView(session: session)
        case .choosingHousehold:
            HouseholdSetupView(session: session)
        case .householdLookupFailed:
            HouseholdLookupFailedView(session: session)
        case .ready(let ledger):
            SignedInRoot(
                ledger: ledger,
                session: session,
                router: router,
                lockController: lockController,
                settings: settings,
                appearanceState: appearanceState,
                authenticator: authenticator
            )
            // A different household, or an erased one, is a different
            // environment, not an update.
            .id("\(ledger.householdID.ledgerText)-\(session.ledgerGeneration)")
        }
    }
}

/// The tab shell for one open household, and the recurring catch-up pass.
///
/// ## Why the catch-up pass runs on every foreground
/// It is cheap and idempotent (a second run with the same `asOf` inserts
/// nothing), and it is what makes a bill dated "today" appear for someone who
/// left the app open overnight. Two family phones running it at once post the
/// same rows: each occurrence's id is derived, not random.
private struct SignedInRoot: View {

    private let router: AppRouter
    private let lockController: AppLockController
    private let session: AppSession

    @State private var appEnvironment: AppEnvironment
    @State private var launchFailureMessage: String?
    @State private var legacySummary: LegacyLedgerImporter.Summary?
    @State private var importResult: String?
    @State private var firstRun: FirstRunState = .checking
    @State private var tour: TourController
    @Environment(\.scenePhase) private var scenePhase

    /// Whether the tutorial or setup still has to be shown before the ledger.
    private enum FirstRunState: Equatable {
        /// Waiting for the household to sync, so its accounts are on the phone.
        case checking
        case needed(setup: Bool, tutorial: Bool)
        case done
    }

    init(
        ledger: LedgerContext,
        session: AppSession,
        router: AppRouter,
        lockController: AppLockController,
        settings: any SettingsStore,
        appearanceState: AppearanceState,
        authenticator: any BiometricAuthenticating
    ) {
        self.router = router
        self.lockController = lockController
        self.session = session
        _tour = State(initialValue: TourController(userID: ledger.userID))
        _appEnvironment = State(initialValue: AppEnvironment(
            ledger: ledger,
            session: session,
            settings: settings,
            appearanceState: appearanceState,
            authenticator: authenticator
        ))
    }

    var body: some View {
        Group {
            switch firstRun {
            case .checking:
                ZStack {
                    Palette.canvas.ignoresSafeArea()
                    VStack(spacing: Spacing.m) {
                        ProgressView()
                        Text("Getting your household ready\u{2026}")
                            .font(Typography.body)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            case .needed(let setup, let tutorial):
                FirstRunView(
                    needsSetup: setup,
                    showTutorial: tutorial,
                    service: HouseholdSetupService(writer: appEnvironment.ledgerContext.writer)
                ) {
                    firstRun = .done
                }
            case .done:
                ledgerShell
            }
        }
        .environment(appEnvironment)
        .environment(tour)
        .task {
            await checkFirstRun()
        }
    }

    /// Decides whether this household still needs setting up. A household with
    /// no accounts has not finished setup: setup saves its accounts and
    /// categories in one transaction, so there is no in-between state.
    private func checkFirstRun() async {
        let context = appEnvironment.ledgerContext
        try? await context.database.waitForFirstSync()
        func accountCount() async -> Int {
            (try? await context.database.get(
                sql: "SELECT count(*) FROM accounts WHERE household_id = ?",
                parameters: [context.householdID.ledgerText]
            ) { row in try row.getInt(index: 0) }) ?? 0
        }
        var accounts = await accountCount()
        if session.consumeExpectsEmptyLedger() {
            // Just erased: the deletions are on their way down from the server.
            for _ in 0..<60 where accounts > 0 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                accounts = await accountCount()
            }
        }
        let setup = accounts == 0
        let tutorial = !TutorialView.hasBeenSeen
        firstRun = (setup || tutorial) ? .needed(setup: setup, tutorial: tutorial) : .done
    }

    private var ledgerShell: some View {
        VStack(spacing: 0) {
            if let launchFailureMessage {
                ErrorBanner(message: launchFailureMessage) {
                    self.launchFailureMessage = nil
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.s)
            }

            syncProblems

            MainTabView(
                router: router,
                appEnvironment: appEnvironment,
                lockController: lockController
            )
        }
        .background(Palette.canvas)
        .tourOverlay(tour) { deleteEntry in
            Task { await finishTour(deletingEntry: deleteEntry) }
        }
        .task {
            await postDueRecurrences()
            await offerLegacyImport()
            // After the import offer, so two things never ask at once.
            if legacySummary == nil { tour.startIfNeeded() }
        }
        .onChange(of: legacySummary == nil) { _, answered in
            if answered { tour.startIfNeeded() }
        }
        // Each step shows its own tab.
        .onChange(of: tour.current?.tab) { _, tab in
            if let tab { router.selectedTab = tab }
        }
        // The first-entry step hands over to the real editor and back.
        .onChange(of: router.isPresentingTransactionEditor) { _, presenting in
            let entries = Set(appEnvironment.ledger.transactions.map(\.id))
            if presenting {
                tour.editorOpened(existingEntries: entries)
            } else {
                Task { await noticeNewEntry(before: entries) }
            }
        }
        .alert(
            "Bring over this phone's ledger?",
            isPresented: Binding(get: { legacySummary != nil }, set: { if !$0 { legacySummary = nil } }),
            presenting: legacySummary
        ) { _ in
            Button("Add to household") { Task { await importLegacy() } }
            Button("Not now", role: .cancel) {}
            Button("Don't add it", role: .destructive) {
                LegacyLedgerImporter(userID: appEnvironment.ledgerContext.userID).markDecided()
            }
        } message: { summary in
            Text(Self.describe(summary))
        }
        .alert(
            "Ledger added",
            isPresented: Binding(get: { importResult != nil }, set: { if !$0 { importResult = nil } }),
            presenting: importResult
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await postDueRecurrences() }
        }
    }

    /// Waits briefly for a just-saved entry to arrive in the ledger store,
    /// then tells the tour whether one was made.
    private func noticeNewEntry(before: Set<UUID>) async {
        var entries = Set(appEnvironment.ledger.transactions.map(\.id))
        for _ in 0..<20 where entries == before {
            try? await Task.sleep(nanoseconds: 100_000_000)
            entries = Set(appEnvironment.ledger.transactions.map(\.id))
        }
        tour.editorClosed(currentEntries: entries)
    }

    private func finishTour(deletingEntry: Bool) async {
        if deletingEntry, let id = tour.createdEntryID {
            do {
                try await appEnvironment.transactionService.delete(id)
            } catch {
                launchFailureMessage = "Couldn't delete the test entry. You can swipe it left in the Ledger to delete it."
            }
        }
        tour.forgetCreatedEntry()
        tour.skip()
        router.selectedTab = .home
    }

    /// Problems the user must hear about: changes the server refused, and a
    /// ledger that stopped refreshing.
    @ViewBuilder
    private var syncProblems: some View {
        let ledger = appEnvironment.ledger
        if !ledger.rejectedChanges.isEmpty {
            let count = ledger.rejectedChanges.count
            ErrorBanner(
                message: "\(count) change\(count == 1 ? "" : "s") from this phone couldn't be saved to your household, usually because another phone deleted what \(count == 1 ? "it" : "they") referred to. Please re-enter \(count == 1 ? "it" : "them") if still needed."
            ) {
                Task { await ledger.clearRejectedChanges() }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.s)
        }
        if ledger.failure != nil || ledger.unreadableRowCount > 0 {
            ErrorBanner(message: "Part of your ledger couldn't be loaded on this phone. Close Baseline and open it again; if this keeps happening, update the app.")
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.s)
        }
    }

    /// Offers, once, to copy a ledger recorded before sync into the household.
    ///
    /// Waits for the first sync so the household's own categories and accounts
    /// are on the phone to match against; offline, the offer simply comes later.
    private func offerLegacyImport() async {
        let importer = LegacyLedgerImporter(userID: appEnvironment.ledgerContext.userID)
        guard !importer.isDecided else { return }
        do {
            try await appEnvironment.ledgerContext.database.waitForFirstSync()
        } catch {
            return
        }
        legacySummary = await importer.pendingSummary(for: appEnvironment.ledgerContext.writer)
    }

    private func importLegacy() async {
        do {
            let summary = try await LegacyLedgerImporter(userID: appEnvironment.ledgerContext.userID)
                .importAll(into: appEnvironment.ledgerContext.writer)
            importResult = "Added " + Self.describe(summary, prefix: false)
                + "."
        } catch let serviceError as ServiceError {
            launchFailureMessage = serviceError.message
        } catch {
            launchFailureMessage = "Couldn't add this phone's ledger. Nothing was changed; you'll be asked again next time."
        }
    }

    private static func describe(_ summary: LegacyLedgerImporter.Summary, prefix: Bool = true) -> String {
        let parts = [
            (summary.transactions, "entry", "entries"),
            (summary.accounts, "account", "accounts"),
            (summary.categories, "category", "categories"),
            (summary.recurringRules, "recurring item", "recurring items"),
            (summary.budgets, "budget", "budgets"),
        ]
        .filter { $0.0 > 0 }
        .map { "\($0.0) \($0.0 == 1 ? $0.1 : $0.2)" }
        let list = ListFormatter.localizedString(byJoining: parts)
        guard prefix else { return list }
        return "This phone has \(list) recorded before Baseline started syncing. Add them to your household so the whole family sees them?"
    }

    private func postDueRecurrences() async {
        do {
            try await appEnvironment.recurringService.postDueOccurrences(
                asOf: Date(),
                calendar: appEnvironment.calendar
            )
        } catch let serviceError as ServiceError {
            launchFailureMessage = serviceError.message
        } catch {
            launchFailureMessage = "Couldn't add your recurring items. They'll be added next time the app opens."
        }
    }
}
