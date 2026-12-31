import SwiftUI

/// The app entry point.
///
/// ## Why this is a SwiftUI `App` and not a `UIApplicationDelegate`
/// Not a style choice. The security layer reads `@Environment(\.scenePhase)`:
/// `AppLockGate` uses it to draw ``PrivacyCoverView`` before the system takes its
/// app-switcher snapshot, and to hand `.background` to
/// ``AppLockController/handleScenePhase(_:)`` so the lock re-arms. `scenePhase`
/// is only populated under the SwiftUI app lifecycle; under UIKit it reads
/// `.active` forever, with no warning, and the app would look protected without
/// being so.
///
/// ## What happens here, once
/// The long-lived objects are built in `init()`: the preference store, the one
/// authenticator shared by the lock and the privacy settings screen, the lock
/// controller, the router and the ``AppSession`` that owns sign-in and the synced
/// ledger. Everything that needs the network or the database happens later, in
/// ``RootView``'s `.task`, where a failure has a screen to be reported on.

@main
struct BaselineApp: App {

    /// Held for the life of the app; it covers sheets in the app-switcher
    /// snapshot, which ``AppLockGate``'s overlay cannot reach.
    private let privacyShield = PrivacyShield()

    private let settings: any SettingsStore
    private let authenticator: any BiometricAuthenticating
    private let lockController: AppLockController
    private let router: AppRouter
    private let session: AppSession

    init() {
        let settings = UserDefaultsSettingsStore()
        self.settings = settings

        // One authenticator, two owners. `AppLockController` runs the unlock
        // attempt; `AppEnvironment` hands the same object to the privacy settings
        // screen, which must probe the same `LAContext`-backed object the gate
        // authenticates through, or the toggle and the lock could disagree.
        let authenticator = LocalAuthenticator()
        self.authenticator = authenticator

        self.lockController = AppLockController(
            authenticator: authenticator,
            settings: settings
        )
        self.router = AppRouter()
        self.session = AppSession()
    }

    var body: some Scene {
        WindowGroup {
            RootView(
                session: session,
                router: router,
                lockController: lockController,
                settings: settings,
                authenticator: authenticator
            )
            .environment(router)
            .environment(lockController)
            // Applied in code rather than through
            // ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME, which would require
            // a colour set in the deliberately minimal asset catalogue.
            .tint(Palette.accent)
            .onOpenURL { url in
                // `baseline://` is not registered with iOS yet, so this is
                // reachable only from inside the app. The parser, router and
                // destinations are in place and tested.
                if let link = DeepLinkParser().parse(url) {
                    router.open(link)
                }
            }
        }
    }
}
