import SwiftUI

/// Wraps the app's real content and decides whether it is allowed to exist.
///
/// ## Excluding is not the same as covering
///
/// The content is behind an `if`/`else`, so while the app is locked it is **not in
/// the view hierarchy at all**. That distinction is the whole point of this type,
/// and the tempting alternatives are all wrong in the same way:
///
/// * `.overlay { LockScreenView() }` leaves the content mounted underneath.
/// * `.opacity(0)` leaves it mounted and merely invisible.
/// * `.blur(...)` leaves it mounted and *legible* at large type sizes.
///
/// A mounted view is a live view: its `@Query`s run, its `onAppear` fires, its
/// balances are laid out and composited into the window. The window is what iOS
/// photographs for the app switcher, and a composited balance underneath an opaque
/// lock screen is still a balance in the render tree. Worse, SwiftUI is free to
/// animate, reorder or partially redraw those layers, and every such case is one
/// frame where the numbers are on screen. Not constructing the content is the only
/// version of this that has no failure mode.
///
/// ## The two responsibilities that are not the lock
///
/// 1. **The privacy cover**, drawn whenever the scene is not `.active`. This is
///    separate from the lock on purpose: it must appear even for a user who never
///    armed the lock, because the app-switcher snapshot is taken regardless. See
///    ``PrivacyCoverView``. This overlay cannot reach a presented sheet;
///    ``PrivacyShield`` covers those from a window of its own.
///
/// 2. **Forwarding scene phases** to ``AppLockController/handleScenePhase(_:)``.
///    The controller — not this view — owns the rules about which phases matter,
///    so the forwarding here is unconditional and opinion-free.
///
/// ## Why `bootstrap()` runs here
///
/// Because this is the only place guaranteed to exist before the content does.
/// Leaving it to the app entry point would mean the gate is unusable unless its
/// caller remembers one extra line, and forgetting that line fails *open* — the app
/// would simply never lock. ``AppLockController/bootstrap()`` is written to be safe
/// to call again for exactly this reason.
struct AppLockGate<Content: View>: View {

    private let controller: AppLockController
    private let content: () -> Content

    /// Read here rather than inside ``PrivacyCoverView`` so the cover stays a dumb,
    /// unconditional rectangle with no environment dependency — which is also what
    /// lets it be previewed on its own.
    @Environment(\.scenePhase) private var scenePhase

    init(controller: AppLockController, @ViewBuilder content: @escaping () -> Content) {
        self.controller = controller
        self.content = content
    }

    var body: some View {
        gatedContent
            .overlay {
                if scenePhase != .active {
                    PrivacyCoverView()
                }
            }
            .task {
                await controller.bootstrap()
            }
            .onChange(of: scenePhase) { _, newPhase in
                controller.handleScenePhase(newPhase)
            }
    }

    /// One `if`/`else`, so exactly one of the two branches is ever built.
    ///
    /// `.unavailable` groups with `.unlocked`: a device that cannot verify its owner
    /// gets the full app, because the alternative is locking someone out of their
    /// own records with no way back in. `.authenticating` groups with `.locked`,
    /// because the content must stay unbuilt for the whole attempt — including the
    /// moment the system sheet is dismissed, which is when a premature unlock would
    /// be visible.
    @ViewBuilder
    private var gatedContent: some View {
        if controller.phase == .unlocked || controller.phase == .unavailable {
            content()
        } else {
            LockScreenView(controller: controller)
        }
    }
}

#Preview {
    AppLockGate(
        controller: AppLockController(
            authenticator: StubAuthenticator(fallbackOutcome: .cancelled),
            settings: InMemorySettingsStore(appLockEnabled: true)
        )
    ) {
        Text("Protected content")
            .font(Typography.titleL)
            .foregroundStyle(Palette.textPrimary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas)
    }
    .preferredColorScheme(.dark)
}
