import SwiftData
import SwiftUI

/// The app's content root: the lock gate, the tab shell, and the two pieces of
/// launch work that must happen exactly once per appearance.
///
/// ## Why the launch work lives in a `.task` and not in an `init`
/// Seeding and the recurring catch-up pass are both *writes*, and both are
/// triggered from a single `.task` on this view rather than from `BaselineApp.init`
/// or from any view's `init`. Three reasons, each of which has bitten real apps:
///
/// * **An `App` and a view may both be initialized more than once.** SwiftUI
///   creates and discards view values freely, a scene can be rebuilt, and an iPad
///   can show two windows of the same app. Work in an `init` runs an unpredictable
///   number of times, so any write placed there needs its own idempotency story on
///   top of the one the data layer already has.
/// * **Previews run the same code.** Xcode's canvas instantiates this view
///   repeatedly against a throwaway container; an `init` that seeds would seed on
///   every canvas refresh.
/// * **An `init` has nowhere to report a failure.** There is no view on screen and
///   no state to set, so a thrown error can only be swallowed or crash the launch.
///   From a `.task` there is a banner to put it in — which is what
///   ``launchFailureMessage`` is.
///
/// `.task` also runs *after* the container is resolved and the environment is
/// injected, which an `init` cannot guarantee.
///
/// ## Why nothing is written when storage has degraded
/// When the app is running on the throwaway in-memory container, both launch
/// writes are skipped. The recurring pass is simply pointless there (an empty
/// store has no rules), and seeding a container that is discarded at the end of
/// the session buys the user nothing while writing the `UserDefaults` seed stamp,
/// which **outlives the in-memory store**. That stamp is no longer able to
/// suppress a later real seed — ``DataSeeder`` asks the store, not the stamp —
/// but writing a "this store is seeded" record on behalf of a store that is about
/// to cease to exist is still a lie in a file that survives, so it is not done.
struct RootView: View {

    private let appEnvironment: AppEnvironment
    private let router: AppRouter
    private let lockController: AppLockController
    private let storageFailure: StorageUnavailableBanner.Cause?

    /// Dependencies are passed in rather than read from the environment.
    ///
    /// This view is created by ``BaselineApp`` at the one point where all three
    /// objects definitely exist. Reading them back out of the environment would
    /// mean either an optional to unwrap on every use or a non-optional
    /// `@Environment` lookup that traps if an injection line is ever forgotten —
    /// a runtime failure where an initializer parameter gives a compile error.
    /// The same objects *are* also injected into the environment, for the feature
    /// views further down that cannot be handed them directly.
    ///
    /// - Parameter storageFailure: `nil` on a healthy launch. Non-`nil` when the
    ///   app is running on the in-memory fallback container, carrying *why* — the
    ///   banner's two causes read very differently to a user, and this view is not
    ///   in a position to work out which one applies. ``BaselineApp`` derives it
    ///   from the resolution's `persistentStoreError`.
    init(
        appEnvironment: AppEnvironment,
        router: AppRouter,
        lockController: AppLockController,
        storageFailure: StorageUnavailableBanner.Cause?
    ) {
        self.appEnvironment = appEnvironment
        self.router = router
        self.lockController = lockController
        self.storageFailure = storageFailure
    }

    /// Whether this session is running on the in-memory fallback.
    ///
    /// The launch writes only care *that* storage degraded, not why, so they read
    /// this rather than matching on the cause and having to be revisited every
    /// time a case is added.
    private var storageIsFallback: Bool { storageFailure != nil }

    @Environment(\.scenePhase) private var scenePhase

    /// Set when a launch write fails. Dismissible, unlike the storage banner:
    /// this one describes a single failed operation that will be retried on the
    /// next foreground, not a condition that lasts the whole session.
    @State private var launchFailureMessage: String?

    /// Guards the launch work against a second `.task` invocation.
    ///
    /// `.task` runs once per appearance, and an appearance can happen again — a
    /// scene rebuild, a second window. The data layer is idempotent, so a repeat
    /// would be harmless rather than wrong; this flag just keeps it from being
    /// paid for twice.
    @State private var hasRunLaunchWork = false

    var body: some View {
        AppLockGate(controller: lockController) {
            VStack(spacing: 0) {
                if let storageFailure {
                    StorageUnavailableBanner(cause: storageFailure)
                }

                if let launchFailureMessage {
                    ErrorBanner(message: launchFailureMessage) {
                        self.launchFailureMessage = nil
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.s)
                }

                MainTabView(
                    router: router,
                    appEnvironment: appEnvironment,
                    lockController: lockController
                )
            }
            .background(Palette.canvas)
        }
        // On the gate rather than inside its content closure, and the difference
        // is visible at launch. `AppLockGate` does not *cover* the content while
        // locked, it declines to build it (see the type's own note), so a
        // `.preferredColorScheme` declared in that closure would not exist while
        // the lock screen is up — the one screen a user sees before anything else
        // would render in whatever scheme the system felt like, then snap to
        // theirs the instant they unlocked.
        //
        // Read from `AppEnvironment.appearance`, the observable mirror, and not
        // from `settings.appearance`: the store is not observable, so a theme
        // change in Settings would leave this modifier holding the old value until
        // something unrelated forced a redraw. This is the single place the
        // preference is applied for a launch that has a container; `BaselineApp`
        // deliberately no longer applies it too.
        .preferredColorScheme(appEnvironment.appearance.preferredColorScheme)
        // Outside the gate on purpose: seeding and the catch-up pass must happen
        // whether or not the user has unlocked yet, so the app is ready the
        // instant they do. Neither draws anything.
        .task {
            await runLaunchWork()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            // Re-run on every foreground. The pass is designed to be cheap and
            // idempotent — a second run with the same `asOf` inserts nothing —
            // and it is the only thing that makes a bill dated "today" appear
            // for a user who left the app open overnight.
            postDueRecurrences()
        }
    }

    // MARK: - Launch work

    private func runLaunchWork() async {
        // Called here as well as from `AppLockGate`'s own `.task`, which is safe
        // by design: `bootstrap()` is explicitly documented as re-entrant and
        // returns immediately while an authentication attempt is in flight. The
        // duplication is deliberate — the gate cannot rely on its caller
        // remembering this line, and forgetting it would fail *open*.
        await lockController.bootstrap()

        guard !hasRunLaunchWork else { return }
        hasRunLaunchWork = true

        guard !storageIsFallback else { return }

        seedIfNeeded()
        postDueRecurrences()
    }

    private func seedIfNeeded() {
        do {
            try DataSeeder().seedIfNeeded(context: appEnvironment.modelContext)
        } catch {
            report(error, fallback: "Couldn't set up your starting accounts and categories. They'll be added next time the app opens.")
        }
    }

    private func postDueRecurrences() {
        guard !storageIsFallback else { return }

        do {
            try appEnvironment.recurringPostingService.postDueOccurrences(
                asOf: Date(),
                calendar: appEnvironment.calendar
            )
        } catch {
            report(error, fallback: "Couldn't add your recurring items. They'll be added next time the app opens.")
        }
    }

    /// Surfaces a failure as a banner.
    ///
    /// `ServiceError` already carries copy written for a user, so that is
    /// preferred; anything else gets the caller's sentence rather than a raw
    /// `localizedDescription`, which tends to be framework jargon. Either way the
    /// error is *shown* — never swallowed, and never a reason to crash: nothing
    /// either of these two operations does is required for the app to be usable.
    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            launchFailureMessage = serviceError.message
        } else {
            launchFailureMessage = fallback
        }
    }
}

#Preview {
    RootView(
        appEnvironment: PreviewSupport.environment,
        router: PreviewSupport.router,
        lockController: PreviewSupport.lockController,
        storageFailure: nil
    )
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .environment(PreviewSupport.lockController)
    .tint(Palette.accent)
    .preferredColorScheme(.dark)
}

#Preview("Storage unavailable") {
    RootView(
        appEnvironment: PreviewSupport.environment,
        router: PreviewSupport.router,
        lockController: PreviewSupport.lockController,
        storageFailure: .storeUnreadable
    )
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .environment(PreviewSupport.lockController)
    .tint(Palette.accent)
    .preferredColorScheme(.dark)
}

#Preview("Backup protection unavailable") {
    RootView(
        appEnvironment: PreviewSupport.environment,
        router: PreviewSupport.router,
        lockController: PreviewSupport.lockController,
        storageFailure: .backupProtectionUnavailable
    )
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .environment(PreviewSupport.lockController)
    .tint(Palette.accent)
    .preferredColorScheme(.dark)
}
