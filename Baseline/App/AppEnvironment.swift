import Foundation
import Observation

/// The app's assembled dependencies: one object that owns every repository and
/// service, built once per signed-in household from its ``LedgerContext``.
///
/// ## Why a container object
/// Each view asks for the object it needs and never for the machinery behind
/// it. A view that built its own service would have to change every time a
/// service gained a dependency, and could not be handed a different one in a
/// preview or a test.
///
/// ## Why the repositories are existentials and the services are concrete
/// The repository protocols exist precisely so a screen can be driven by a
/// hand-built double, so those are stored as `any …Repository`. The services are
/// concrete `struct`s with no protocol — inventing one now would be a layer of
/// indirection with a single implementation on either side of it.
///
/// ## Lifetime
/// One instance per open household, created by ``RootView`` when the session
/// becomes ready and injected with `.environment(_:)`. It is `@MainActor`
/// because the ledger store it reads from is.
@Observable
@MainActor
final class AppEnvironment {

    /// The household's ledger, kept current by PowerSync. Screens read its
    /// lists directly, which is what makes them update when another family
    /// member changes something.
    let ledger: LedgerStore

    /// The open household: its database and id, for work that needs more than
    /// the services, such as waiting for the first sync.
    let ledgerContext: LedgerContext

    /// The signed-in session, for signing out and inviting family members.
    /// `nil` in previews.
    let session: AppSession?

    /// The shared preference store. Reference-typed, so everything holding it
    /// sees everything else's writes.
    let settings: any SettingsStore

    /// The biometric seam, exposed so a feature can run an attempt of its own.
    ///
    /// ## Why this is here when ``AppLockController`` already holds one
    /// The controller's authenticator is `private`, and deliberately so: the
    /// controller owns the *unlock* attempt and nothing else should be able to
    /// start one behind its back. But arming the lock is a different question
    /// from answering it. ``PrivacySettingsView`` has to prove the user is who
    /// they say they are **before** it persists `isLockEnabled` — the setter on
    /// the controller writes unconditionally, so a mis-tap would otherwise arm a
    /// lock the user discovers at the next launch, which is the moment they can
    /// do least about it — and it has to read ``BiometricAuthenticating/availability``
    /// to decide whether the toggle is enabled at all and what to say underneath
    /// it when it is not.
    ///
    /// Both of those need the same object the lock gate authenticates through.
    /// ``BaselineApp`` therefore builds one ``LocalAuthenticator`` and hands it
    /// to this type *and* to the controller: a second instance would compile and
    /// would usually agree, but it is a different `LAContext`-backed object, so
    /// the screen's availability probe and the gate's real attempt could report
    /// different answers about the same device.
    let authenticator: any BiometricAuthenticating

    // MARK: - Repositories (read paths)

    let accounts: any AccountRepository
    let categories: any CategoryRepository
    let transactions: any TransactionRepository
    let budgets: any BudgetRepository
    let recurringRules: any RecurringRuleRepository

    // MARK: - Services (write paths)

    let accountService: AccountService
    let categoryService: CategoryService
    let transactionService: TransactionService
    let budgetService: BudgetService
    let recurringService: RecurringService
    let envelopeService: EnvelopeService

    /// Mirror of ``SettingsStore/balancesHidden``.
    ///
    /// A **stored** property with a hand-written accessor pair rather than a
    /// computed pass-through to `settings.balancesHidden`, and the reason is the
    /// same one documented on ``AppLockController/isLockEnabled``:
    /// `@Observable` can only track *stored* state. A computed property that read
    /// straight through to the store would register no dependency at all, so a
    /// `Toggle` bound to it would flip its own knob and every balance on screen
    /// would keep rendering the old value until something unrelated forced a
    /// redraw. Writing through this property keeps the observable mirror and the
    /// persisted value in step; nothing should write `settings.balancesHidden`
    /// directly.
    var balancesHidden: Bool {
        get { balancesHiddenMirror }
        set {
            balancesHiddenMirror = newValue
            settings.balancesHidden = newValue
        }
    }

    private var balancesHiddenMirror: Bool

    /// Mirror of ``SettingsStore/appearance``.
    ///
    /// Stored-with-accessors for exactly the reason ``balancesHidden`` above is:
    /// `@Observable` can only track *stored* state, so a computed pass-through to
    /// `settings.appearance` would register no dependency on anything. The theme
    /// control in ``SettingsView`` is bound here, and bound to a pass-through it
    /// would move its own segment and change nothing on screen — the tab bar, the
    /// canvas and the other four tabs would all keep rendering the old scheme
    /// until something unrelated forced a redraw.
    ///
    /// This is also the property ``RootView`` reads for
    /// `.preferredColorScheme(_:)`, which is what makes the change app-wide and
    /// immediate rather than "next launch". Nothing should write
    /// `settings.appearance` directly; writing it here keeps the observable
    /// mirror and the persisted value in step.
    var appearance: AppAppearance {
        get { appearanceState.appearance }
        set { appearanceState.appearance = newValue }
    }

    /// Shared with ``RootView``, which applies the scheme; see ``AppearanceState``.
    private let appearanceState: AppearanceState

    /// Assembles everything for one household.
    ///
    /// - Parameters:
    ///   - ledger: The open household ledger.
    ///   - session: The signed-in session; `nil` in previews.
    ///   - settings: The preference store. Production passes
    ///     `UserDefaultsSettingsStore`; previews and tests pass
    ///     `InMemorySettingsStore`.
    ///   - authenticator: The biometric seam. Must be the **same instance** the
    ///     app's ``AppLockController`` was built with; see the property's note.
    init(
        ledger: LedgerContext,
        session: AppSession?,
        settings: any SettingsStore,
        appearanceState: AppearanceState? = nil,
        authenticator: any BiometricAuthenticating
    ) {
        self.ledger = ledger.store
        self.ledgerContext = ledger
        self.session = session
        self.settings = settings
        self.authenticator = authenticator
        self.balancesHiddenMirror = settings.balancesHidden
        self.appearanceState = appearanceState ?? AppearanceState(settings: settings)

        self.accounts = StoreAccountRepository(store: ledger.store)
        self.categories = StoreCategoryRepository(store: ledger.store)
        self.transactions = StoreTransactionRepository(store: ledger.store)
        self.budgets = StoreBudgetRepository(store: ledger.store)
        self.recurringRules = StoreRecurringRuleRepository(store: ledger.store)

        let writer = ledger.writer
        self.accountService = AccountService(writer: writer)
        self.categoryService = CategoryService(writer: writer)
        self.transactionService = TransactionService(writer: writer)
        self.budgetService = BudgetService(writer: writer)
        self.recurringService = RecurringService(writer: writer)
        self.envelopeService = EnvelopeService(writer: writer)
    }

    /// The calendar date-dependent work should use.
    ///
    /// `Calendar.current` with the user's week-start override applied when they
    /// have set one — `nil` means "let the locale decide", which is why this is
    /// not a plain `Bool` anywhere in the app.
    ///
    /// Computed rather than stored so it always reflects the current preference
    /// and the current time zone (both of which can change while the app runs —
    /// a user crossing a time zone mid-flight is the ordinary case). It is
    /// therefore *not* observable: a screen that must redraw the moment the
    /// week-start preference changes should observe that preference where it is
    /// edited, not this.
    var calendar: Calendar {
        var calendar = Calendar.current
        if let startsOnMonday = settings.weekStartsOnMonday {
            calendar.firstWeekday = startsOnMonday ? 2 : 1
        }
        return calendar
    }
}
