import Observation
import SwiftUI

/// The app-lock state machine.
///
/// Owns one question — *may the user see their money right now?* — and every rule
/// that changes the answer. The rules below are not arbitrary; each one exists
/// because the obvious implementation has a specific, reproducible bug, and each
/// is documented with the bug it kills so nobody "simplifies" it back.
///
/// ## Why `SwiftUI` is imported here
///
/// For ``ScenePhase`` only. This is the Security layer, not `Baseline/Domain/`,
/// so the Foundation-only rule does not apply — and the alternative would be a
/// hand-rolled mirror of `ScenePhase` that every call site has to translate into,
/// which buys nothing but a mapping function to get wrong.
///
/// ## Why `any` and not `some`
///
/// ``BiometricAuthenticating`` and ``SettingsStore`` have no associated types and
/// no `Self` requirements, so both are usable as existentials. The controller is
/// **not** generic over its dependencies on purpose: it is stored in a view
/// hierarchy and passed to ``AppLockGate`` and ``LockScreenView``, and making it
/// generic would force both of those views to carry two type parameters they have
/// no use for. `any` at the boundary keeps the type name short everywhere it is
/// written down.
@Observable
@MainActor
final class AppLockController {

    /// Where the lock currently stands.
    ///
    /// `unavailable` is deliberately *not* an error state — see
    /// ``bootstrap()`` for the full reasoning.
    enum Phase: Equatable {
        /// Content may be shown.
        case unlocked
        /// Content must not be shown; the lock screen is up.
        case locked
        /// An attempt is in flight. The system sheet is on screen.
        case authenticating
        /// The device cannot verify its owner. Content may be shown.
        case unavailable
    }

    private(set) var phase: Phase

    /// A sentence to show on the lock screen, or `nil` when there is nothing to
    /// say. Cleared on success, and never set by a cancellation.
    private(set) var lastFailureMessage: String?

    /// Mirror of the persisted preference.
    ///
    /// A stored property rather than a straight pass-through to `settings`,
    /// because `@Observable` can only track *stored* state: a computed
    /// `isLockEnabled` that read `settings.appLockEnabled` directly would never
    /// register a dependency, so a settings toggle bound to it would not refresh
    /// when the value changed. The controller is therefore the owner of this
    /// preference — write it through ``isLockEnabled``, not through the store.
    private var lockEnabledMirror: Bool

    private let authenticator: any BiometricAuthenticating
    private let settings: any SettingsStore

    /// Shown by the system inside its own sheet. A complete sentence, because
    /// the system renders it verbatim below the sensor prompt.
    private static let unlockReason = "Confirm it's you to open your ledger."

    /// - Parameters:
    ///   - authenticator: The biometric seam. Real one in the app, stub in tests
    ///     and previews.
    ///   - settings: Shared, reference-typed preference store.
    init(authenticator: any BiometricAuthenticating, settings: any SettingsStore) {
        self.authenticator = authenticator
        self.settings = settings
        self.lockEnabledMirror = settings.appLockEnabled

        // Starts locked when the preference says so, *before* `bootstrap()` has
        // had a chance to run. Starting `.unlocked` and correcting a moment later
        // would render one frame of the real content — and one frame is enough
        // for the window snapshot the system may take on the way in.
        self.phase = settings.appLockEnabled ? .locked : .unlocked
    }

    /// Whether the app lock is armed.
    ///
    /// Turning it **off while locked unlocks immediately**: the user has already
    /// proved they can reach the settings screen, and leaving the lock screen up
    /// after they switched the feature off is a dead end with no way out.
    ///
    /// Turning it **on** only persists. It takes effect the next time the app is
    /// backgrounded, which is the earliest moment locking is not simply hostile.
    var isLockEnabled: Bool {
        get { lockEnabledMirror }
        set {
            lockEnabledMirror = newValue
            settings.appLockEnabled = newValue

            if !newValue, phase == .locked {
                phase = .unlocked
                lastFailureMessage = nil
            }
        }
    }

    // MARK: - Lifecycle

    /// Decides the opening phase, once, at launch.
    ///
    /// Three outcomes:
    ///
    /// * Lock disabled → `.unlocked`.
    /// * Lock enabled but the device cannot verify its owner → `.unavailable`,
    ///   **and the persisted preference is forced back to `false`**.
    /// * Otherwise → `.locked`.
    ///
    /// ## Why `.unavailable` leaves the app fully usable
    ///
    /// This is a deliberate safety choice, not an oversight. If the user has no
    /// device passcode and no enrolled biometrics, there is nothing the app can
    /// ask them for — and Phase 1 has no app-level PIN to fall back on. Treating
    /// that as "stay locked" would permanently deny someone access to their own
    /// financial records because of a setting they changed on their phone, with no
    /// recovery path inside the app at all. So `.unavailable` behaves as
    /// unlocked-with-an-explanation: the content is shown, and the settings screen
    /// is where the reason gets explained.
    ///
    /// The preference is forced off at the same time so the settings toggle does
    /// not sit there claiming the app is protected when it is not.
    ///
    /// ## Why it is safe to call more than once
    ///
    /// ``AppLockGate`` runs this from `.task`, and an in-flight attempt must not
    /// be stomped on: a second pass while `.authenticating` returns immediately
    /// rather than resetting the phase underneath the system sheet.
    func bootstrap() async {
        guard phase != .authenticating else { return }

        lockEnabledMirror = settings.appLockEnabled

        guard lockEnabledMirror else {
            phase = .unlocked
            return
        }

        guard authenticator.availability.isAvailable else {
            lockEnabledMirror = false
            settings.appLockEnabled = false
            phase = .unavailable
            return
        }

        phase = .locked
    }

    /// Runs one authentication attempt.
    ///
    /// Outcome handling, and why each branch differs:
    ///
    /// * `.success` → `.unlocked`, and ``lastFailureMessage`` is cleared. A stale
    ///   error surviving a successful unlock would reappear on the next lock.
    /// * `.cancelled` → back to `.locked` with **no message**. Cancelling is a
    ///   choice, not a failure; showing "authentication failed" to someone who
    ///   tapped Cancel is the single most common mistake in this flow.
    /// * `.failed(message)` → back to `.locked` with the message, **unless the
    ///   device can no longer evaluate the policy at all**, in which case this
    ///   degrades to `.unavailable` and forces the preference off.
    ///
    /// ## Why `.failed` has an escape hatch
    ///
    /// It is the same rule ``bootstrap()`` states — *if the device cannot verify
    /// its owner, do not hold the user's records hostage* — applied at the only
    /// other place the answer can change. Without it there is a real dead end: the
    /// lock is armed, the user removes their device passcode while the app is
    /// backgrounded, and on return ``LocalAuthenticator`` fails its own
    /// `canEvaluatePolicy` guard and reports `.failed`. Sending that to `.locked`
    /// means every retry fails identically, the settings screen that could switch
    /// the lock off is *behind* the lock, and Phase 1 has no export — so the only
    /// ways out are restoring the passcode or deleting the app and the ledger with
    /// it. The availability check is deliberately live and deliberately *inside*
    /// the `.failed` arm: an ordinary wrong-face failure still has availability, so
    /// it still ends at `.locked` with its message, exactly as before.
    ///
    /// The re-entrancy guard matters because two things call this: the lock
    /// screen's `.task` and its Unlock button. Without the guard, a tap landing
    /// while the sheet is already up queues a second prompt behind the first.
    ///
    /// The post-attempt phase respects ``isLockEnabled`` so that a lock switched
    /// off mid-attempt does not leave the user stranded on the lock screen.
    func authenticate() async {
        guard phase != .authenticating else { return }

        phase = .authenticating
        let outcome = await authenticator.authenticate(reason: Self.unlockReason)

        switch outcome {
        case .success:
            lastFailureMessage = nil
            phase = .unlocked

        case .cancelled:
            lastFailureMessage = nil
            phase = isLockEnabled ? .locked : .unlocked

        case .failed(let message):
            // The device itself has stopped being able to answer the question —
            // not "that wasn't your face", but "there is nothing left to ask".
            // Mirror `bootstrap()`: open the app, force the preference off so the
            // settings screen stops claiming protection, and drop the message,
            // which describes a lock the user no longer has.
            guard authenticator.availability.isAvailable else {
                lockEnabledMirror = false
                settings.appLockEnabled = false
                lastFailureMessage = nil
                phase = .unavailable
                return
            }

            lastFailureMessage = message
            phase = isLockEnabled ? .locked : .unlocked
        }
    }

    // MARK: - Scene phase

    /// Re-arms the lock when the app leaves the screen.
    ///
    /// Four rules, each one a bug that has been shipped by somebody:
    ///
    /// 1. **`.background` only, never `.inactive`.** `.inactive` fires when the
    ///    Face ID sheet itself appears, when Control Center is dragged down, and
    ///    when a notification banner slides in. Locking on `.inactive` therefore
    ///    means: prompt → sheet appears → app goes inactive → app locks → prompt
    ///    again, forever. Privacy during the inactive window is handled by
    ///    ``PrivacyCoverView``, which covers the screen without touching state.
    ///
    /// 2. **Ignored entirely while `.authenticating`.** The system sheet drags the
    ///    scene through phase changes of its own; reacting to them mid-attempt
    ///    tears down the state the attempt is about to resolve into.
    ///
    /// 3. **`.active` never triggers authentication.** ``LockScreenView`` asks
    ///    from its `.task` when it appears. Prompting from `.active` as well
    ///    produces the double-prompt bug — two sheets for one foregrounding.
    ///
    /// 4. **Never lock a device that cannot unlock — asked live, every time.**
    ///    Availability genuinely changes while the app runs, in *both* directions,
    ///    and only the live check survives both of them. A user can remove their
    ///    passcode in Settings and come straight back, which a cached answer would
    ///    miss and lock them out for good. They can equally *add* a passcode after
    ///    launching without one and then arm the lock from the privacy screen —
    ///    and the current ``phase`` is still `.unavailable` at that point, because
    ///    ``bootstrap()`` runs once per appearance and does not re-run on
    ///    foregrounding. An extra `guard phase != .unavailable` here used to sit
    ///    above the live check and silently swallowed exactly that case: the
    ///    toggle read on, the settings screen said "App lock on", and the app
    ///    never locked. It is gone. The live availability check below enforces the
    ///    same rule without the stale-phase bypass, so re-adding it would only
    ///    restore the bug.
    func handleScenePhase(_ newPhase: ScenePhase) {
        guard phase != .authenticating else { return }
        guard newPhase == .background else { return }
        guard isLockEnabled else { return }
        guard authenticator.availability.isAvailable else { return }

        phase = .locked
    }
}
