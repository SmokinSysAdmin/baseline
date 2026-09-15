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
/// never with a bare `ModelContainer(...)`. A schema mismatch, a damaged store or
/// a full disk degrades to an in-memory session with a banner
/// (``StorageUnavailableBanner``), and only a total SwiftData failure — where even
/// a memory-backed store cannot be created — reaches the container-free error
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
        /// Normal and degraded launches both land here; `isFallback` says which.
        case ready(container: ModelContainer, environment: AppEnvironment, isFallback: Bool)
        /// SwiftData could not build any container at all.
        case unavailable(message: String)
    }

    private let settings: any SettingsStore
    private let lockController: AppLockController
    private let router: AppRouter
    private let launchState: LaunchState

    init() {
        let settings = UserDefaultsSettingsStore()
        self.settings = settings
        self.lockController = AppLockController(
            authenticator: LocalAuthenticator(),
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
                settings: settings
            )
            self.launchState = .ready(
                container: resolution.container,
                environment: environment,
                isFallback: resolution.isFallback
            )

        case .failure:
            // The underlying error is deliberately not shown to the user — it is
            // SwiftData internals — but it is what the copy below is about.
            self.launchState = .unavailable(
                message: "The app can't open its data store on this device, so there's nothing it can safely show. Restarting usually clears it; if it doesn't, updating iOS or reinstalling the app will."
            )
        }
    }

    var body: some Scene {
        WindowGroup {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch launchState {
        case .ready(let container, let environment, let isFallback):
            RootView(
                appEnvironment: environment,
                router: router,
                lockController: lockController,
                storageIsFallback: isFallback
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
            .preferredColorScheme(preferredColorScheme)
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

    /// The scheme the user asked for, or `nil` to follow the system.
    ///
    /// Read from the store at `body` evaluation. It is not observable — the
    /// settings screen owns the live toggle and will re-render itself — so a
    /// change made there reaches the whole app on the next launch. That is a
    /// deliberate Phase 1 limit rather than an oversight: making it live would
    /// mean an observable mirror at app level, and the only screen that can
    /// change it already shows the effect locally.
    private var preferredColorScheme: ColorScheme? {
        switch settings.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
