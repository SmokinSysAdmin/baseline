import os
import SwiftData
import SwiftUI

/// The app entry point.
///
/// ## Why this is a SwiftUI `App` and not a `UIApplicationDelegate`
/// Not a style choice. The already-built security layer reads
/// `@Environment(\.scenePhase)` — `AppLockGate` uses it to drop
/// ``PrivacyCoverView`` over the window before the system takes its app-switcher
/// snapshot, and to hand `.background` to
/// ``AppLockController/handleScenePhase(_:)`` so the lock re-arms. `scenePhase`
/// is only populated under the SwiftUI app lifecycle. Under a UIKit lifecycle it
/// reads `.active` forever, with no warning and no error: the privacy cover would
/// never appear and the lock would never re-arm, so the app would look protected
/// and not be. The `@main` type therefore has to be an `App` with a `WindowGroup`.
///
/// ## What happens here, once
/// The `ModelContainer` is built exactly once, in `init()`, through
/// `ModelContainerFactory.makeResilientContainer()` — never with `try!`, and
/// never with a bare `ModelContainer(...)`. A schema mismatch, a damaged store, a
/// full disk, or an unprovable backup exclusion degrades to an in-memory session
/// with a banner (``StorageUnavailableBanner``) whose copy is chosen by
/// ``storageFailure(for:)``, and only a total SwiftData failure — where even a
/// memory-backed store cannot be created — reaches the container-free error
/// screen below.
///
/// Building it in `init()` rather than in a computed property matters: a computed
/// container would be rebuilt on every `body` evaluation, and two live containers
/// over one store file is a data-corrupting bug rather than a performance one.
@main
struct BaselineApp: App {

    /// Everything the scene needs, resolved once at launch.
    ///
    /// Modelled as an enum rather than as an optional container plus a flag so the
    /// error case cannot be read as "ready with no container": the two states carry
    /// different payloads, and `body` has to handle both.
    private enum LaunchState {
        /// Normal and degraded launches both land here; `storageFailure` is `nil`
        /// on a healthy launch and carries the reason on a degraded one.
        case ready(
            container: ModelContainer,
            environment: AppEnvironment,
            storageFailure: StorageUnavailableBanner.Cause?
        )
        /// SwiftData could not build any container at all.
        case unavailable(message: String)
    }

    /// The one logger in the app.
    ///
    /// A degraded launch is invisible from a TestFlight device otherwise: the
    /// user sees a banner, and nobody ever sees *why*. `os.Logger` writes to the
    /// unified log, which a tester can capture with a sysdiagnose and which
    /// Console.app shows live over a cable — no third-party SDK, nothing sent
    /// anywhere, and so nothing that contradicts what ``AboutView`` claims.
    ///
    /// The subsystem is hard-coded rather than read from `Bundle.main` because a
    /// `nil` bundle identifier would silently produce an unfilterable log line.
    private static let logger = Logger(subsystem: "com.unsecureconnection.baseline", category: "storage")

    /// Held for the life of the app; it covers sheets in the app-switcher
    /// snapshot, which ``AppLockGate``'s overlay cannot reach.
    private let privacyShield = PrivacyShield()

    private let settings: any SettingsStore
    private let lockController: AppLockController
    private let router: AppRouter
    private let launchState: LaunchState

    init() {
        let settings = UserDefaultsSettingsStore()
        self.settings = settings

        // One authenticator, two owners — built here rather than inline at each
        // call site. `AppLockController` runs the unlock attempt; `AppEnvironment`
        // hands the same object to the privacy settings screen, which has to
        // confirm the user before it arms the lock and has to read `availability`
        // to know whether the toggle can be enabled at all. Two `LocalAuthenticator`
        // instances would compile and would usually agree, but they are two
        // distinct `LAContext`-backed objects: the screen would then be probing a
        // different object than the gate authenticates through, and the day those
        // two disagree about the device the toggle says one thing and the lock does
        // another.
        let authenticator = LocalAuthenticator()

        self.lockController = AppLockController(
            authenticator: authenticator,
            settings: settings
        )
        self.router = AppRouter()

        switch ModelContainerFactory.makeResilientContainer() {
        case .success(let resolution):
            // `mainContext` rather than a fresh `ModelContext`: SwiftUI's own
            // `@Query` reads the container's main context, so anything the
            // services write through this environment has to land in the same
            // context or the lists on screen would not see it.
            let environment = AppEnvironment(
                context: resolution.container.mainContext,
                settings: settings,
                authenticator: authenticator
            )
            self.launchState = .ready(
                container: resolution.container,
                environment: environment,
                storageFailure: Self.storageFailure(for: resolution)
            )

        case .failure(let error):
            // The underlying error is deliberately not shown to the user — it is
            // SwiftData internals — but it is what the copy below is about, and it
            // is the only thing anyone will have to go on when a tester reports
            // that the app "won't open".
            Self.logger.error(
                "No container could be built; the app cannot start. Underlying error: \(String(describing: error), privacy: .public)"
            )
            self.launchState = .unavailable(
                message: "The app can't open its data store on this device, so there's nothing it can safely show. Restarting usually clears it; if it doesn't, updating iOS or reinstalling the app will."
            )
        }
    }

    /// Turns a container resolution into the banner's cause — and logs the
    /// underlying error, which is the only diagnostic a TestFlight install will
    /// ever produce for a degraded launch.
    ///
    /// The distinction the banner needs is not "what kind of error" in general,
    /// it is exactly one question: did the store fail to open, or did this app
    /// *decline* to open a perfectly good store because ``BackupExclusion`` could
    /// not prove it was out of the device backup? Only the second case is a
    /// ``BackupExclusion/Failure``, and only in that case is it true that the
    /// user's existing data is untouched and fine.
    ///
    /// Both the localized description and the structural one are logged, on
    /// purpose: the first is what ``BackupExclusion/Failure/errorDescription``
    /// writes and reads as a sentence, the second names the enum case and the
    /// wrapped `NSError` that the sentence flattens away. Between them a bug
    /// report from a TestFlight device says something useful.
    private static func storageFailure(
        for resolution: ModelContainerFactory.Resolution
    ) -> StorageUnavailableBanner.Cause? {
        guard resolution.isFallback else { return nil }

        let error = resolution.persistentStoreError
        let reason = error?.localizedDescription ?? "no error was reported"
        logger.error(
            "Persistent store unavailable; running in memory. \(reason, privacy: .public) — \(String(describing: error), privacy: .public)"
        )

        return error is BackupExclusion.Failure ? .backupProtectionUnavailable : .storeUnreadable
    }

    var body: some Scene {
        WindowGroup {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch launchState {
        case .ready(let container, let environment, let storageFailure):
            RootView(
                appEnvironment: environment,
                router: router,
                lockController: lockController,
                storageFailure: storageFailure
            )
            // `.modelContainer(_:)` publishes the container *and* its
            // `mainContext` into the environment, which is what `@Query` in the
            // feature views will read.
            .modelContainer(container)
            // The `@Observable` overloads of `.environment(_:)`: no key path, the
            // type itself is the key, and a view retrieves it with
            // `@Environment(AppEnvironment.self)`.
            .environment(environment)
            .environment(router)
            .environment(lockController)
            // No `.preferredColorScheme(_:)` here on purpose — ``RootView`` owns it
            // for this branch. See the note on ``preferredColorScheme`` below.

            // Applied in code rather than through
            // ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME, which would require
            // a colour set to exist in the asset catalogue — a build setting
            // pointing at a missing asset fails the asset compile, and this
            // project ships a deliberately minimal catalogue.
            .tint(Palette.accent)
            .onOpenURL { url in
                // Reachable today only from inside the app (a notification, an
                // in-app link) because `baseline://` is not registered with iOS
                // yet — `CFBundleURLTypes` is Phase 2 work, alongside the widget
                // or Shortcut that needs it. The wiring exists now so that
                // registration is the only thing left to add: parser, router and
                // destinations are already in place and tested.
                if let link = DeepLinkParser().parse(url) {
                    router.open(link)
                }
            }

        case .unavailable(let message):
            unavailableScreen(message: message)
        }
    }

    /// The last-resort screen: no container, so no tabs, no lock gate, no data.
    ///
    /// Still a real screen rather than a crash, because a crash on launch tells
    /// the user nothing and gives them nothing to try.
    private func unavailableScreen(message: String) -> some View {
        VStack(spacing: Spacing.l) {
            Text("Baseline can't start")
                .font(Typography.titleL)
                .foregroundStyle(Palette.textPrimary)

            ErrorBanner(message: message)
        }
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
        .preferredColorScheme(preferredColorScheme)
    }

    /// The scheme the user asked for, or `nil` to follow the system — applied to
    /// the **container-free error screen only**.
    ///
    /// ## Why the `.ready` branch no longer uses this
    /// It used to, and the note here used to call the resulting relaunch delay a
    /// deliberate Phase 1 limit, on the grounds that "the only screen that can
    /// change it already shows the effect locally". That premise died the day
    /// ``SettingsView`` shipped. The theme control is a `ScopeSelector` inside a
    /// `List`: it can repaint its own row and nothing else. It cannot repaint the
    /// tab bar above it, the canvas behind it, or the four other tabs — so a user
    /// who picks Light watches a light segment sit in a dark app until they
    /// relaunch, which reads as a broken setting rather than as a limit.
    ///
    /// ``RootView`` now applies `appEnvironment.appearance.preferredColorScheme`
    /// instead, and ``AppEnvironment/appearance`` is an observable mirror, so the
    /// whole app repaints on the same turn of the run loop. Leaving this modifier
    /// on the `.ready` branch as well would be two sources of truth for one
    /// setting, with the outer, *non-observable* one winning every argument —
    /// which is the original bug wearing a second coat.
    ///
    /// The `.unavailable` branch keeps it because it has no ``AppEnvironment`` to
    /// read: there is no container, so nothing was assembled. Reading the store
    /// directly is the only option there, and it is correct there, because that
    /// screen has no settings control on it to fall out of step with.
    private var preferredColorScheme: ColorScheme? {
        switch settings.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
