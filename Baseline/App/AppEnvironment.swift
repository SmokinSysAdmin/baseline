import Foundation
import Observation
import SwiftData

/// The app's assembled dependencies: one object that owns every repository and
/// service, built once from the resolved `ModelContainer`.
///
/// ## Why a container object instead of `@Environment(\.modelContext)` everywhere
/// A feature view *could* read the context from the environment and construct
/// `TransactionService(context: context)` on the spot. Two things go wrong when
/// it does. First, the construction is repeated in every view that writes
/// anything, so the day a service gains a dependency (a clock, a logger, a
/// different validator) every one of those call sites has to be found and
/// updated. Second, a view that builds its own service is a view that cannot be
/// handed a different one, which makes previews and tests depend on a real store
/// instead of on whatever the scenario needs. Assembling once here means each
/// view asks for the object it needs and never for the machinery behind it.
///
/// ## Why the repositories are existentials and the services are concrete
/// The repository protocols exist precisely so a screen can be driven by a
/// hand-built double, so those are stored as `any …Repository`. The services are
/// concrete `struct`s with no protocol — inventing one now would be a layer of
/// indirection with a single implementation on either side of it.
///
/// ## Lifetime
/// Exactly one instance per launch, created by ``BaselineApp`` and injected with
/// `.environment(_:)`. It holds a `ModelContext` (the container's `mainContext`),
/// which is why the whole type is `@MainActor`: every repository and service in
/// the data layer is main-actor isolated for the same reason.
@Observable
@MainActor
final class AppEnvironment {

    /// The context every service and repository below was built on.
    ///
    /// Exposed because the launch tasks in ``RootView`` need it directly —
    /// `DataSeeder` takes a context rather than a repository. Feature code should
    /// prefer the repositories and services to reaching for this.
    let modelContext: ModelContext

    /// The shared preference store. Reference-typed, so everything holding it
    /// sees everything else's writes.
    let settings: any SettingsStore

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
    let recurringPostingService: RecurringPostingService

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

    /// Assembles everything from one context.
    ///
    /// - Parameters:
    ///   - context: The resolved container's `mainContext`. Passing the context
    ///     rather than the container keeps this type usable from a test or a
    ///     preview that already has one.
    ///   - settings: The preference store. Production passes
    ///     `UserDefaultsSettingsStore`; previews and tests pass
    ///     `InMemorySettingsStore`.
    init(context: ModelContext, settings: any SettingsStore) {
        self.modelContext = context
        self.settings = settings
        self.balancesHiddenMirror = settings.balancesHidden

        self.accounts = SwiftDataAccountRepository(context: context)
        self.categories = SwiftDataCategoryRepository(context: context)
        self.transactions = SwiftDataTransactionRepository(context: context)
        self.budgets = SwiftDataBudgetRepository(context: context)
        self.recurringRules = SwiftDataRecurringRuleRepository(context: context)

        self.accountService = AccountService(context: context)
        self.categoryService = CategoryService(context: context)
        self.transactionService = TransactionService(context: context)
        self.budgetService = BudgetService(context: context)
        self.recurringPostingService = RecurringPostingService(context: context)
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
