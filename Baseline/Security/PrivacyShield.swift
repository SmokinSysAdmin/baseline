import SwiftUI
import UIKit

/// Puts ``PrivacyCoverView`` in its own window, above everything the app shows,
/// whenever a scene stops being active.
///
/// ## Why a second window
///
/// ``AppLockGate`` also draws the cover, as an `.overlay` on its content. That
/// overlay lives in the root view controller's view, and a SwiftUI `.sheet` is a
/// separately presented view controller *above* it — so with a sheet open the
/// overlay renders underneath the sheet, and the app-switcher snapshot showed the
/// half-typed transaction. Confirmed on a device with TestFlight build 6.
///
/// A `UIWindow` at a level above `.alert` sits over every presentation in the
/// app's own window, sheets and alerts included. The gate's overlay stays as it
/// is: it costs nothing, and it still covers the tabs if this window ever fails to
/// appear.
///
/// ## Why scene notifications and not `scenePhase`
///
/// `UIScene.willDeactivateNotification` is posted synchronously, before iOS takes
/// the snapshot, and it carries the scene the window has to be attached to.
/// `scenePhase` arrives through a SwiftUI update pass and carries no scene.
///
/// The window is shown with `isHidden = false` rather than made key, so the
/// keyboard and first responder in the app's own window are left alone, and a
/// hidden window receives no touches.
@MainActor
final class PrivacyShield {

    /// Above system alerts, so nothing the app presents can sit on top of it.
    static let windowLevel = UIWindow.Level.alert + 1

    private let notificationCenter: NotificationCenter
    private var observers: [NSObjectProtocol] = []
    private var windows: [ObjectIdentifier: UIWindow] = [:]

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        observe(UIScene.willDeactivateNotification) { $0.show(over: $1) }
        observe(UIScene.didActivateNotification) { $0.hide(over: $1) }
        observe(UIScene.didDisconnectNotification) { $0.discard(for: $1) }
    }

    deinit {
        for observer in observers {
            notificationCenter.removeObserver(observer)
        }
    }

    /// Whether the cover window is currently up over `scene`.
    func isShielding(_ scene: UIWindowScene) -> Bool {
        windows[ObjectIdentifier(scene)]?.isHidden == false
    }

    // MARK: - Private

    private func observe(
        _ name: Notification.Name,
        _ action: @escaping (PrivacyShield, UIWindowScene) -> Void
    ) {
        // `queue: nil` runs the block on the posting thread, before `post`
        // returns. UIKit posts scene notifications on the main thread.
        let observer = notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let scene = note.object as? UIWindowScene else { return }
                action(self, scene)
            }
        }
        observers.append(observer)
    }

    private func show(over scene: UIWindowScene) {
        let window = windows[ObjectIdentifier(scene)] ?? makeWindow(for: scene)
        window.isHidden = false
    }

    private func hide(over scene: UIWindowScene) {
        windows[ObjectIdentifier(scene)]?.isHidden = true
    }

    private func discard(for scene: UIWindowScene) {
        windows.removeValue(forKey: ObjectIdentifier(scene))?.isHidden = true
    }

    private func makeWindow(for scene: UIWindowScene) -> UIWindow {
        let window = UIWindow(windowScene: scene)
        window.windowLevel = Self.windowLevel
        window.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        windows[ObjectIdentifier(scene)] = window
        return window
    }
}
