import Observation

/// The state behind the app-lock toggle: an availability snapshot, an arming flow
/// that asks before it persists, and the copy that describes both.
///
/// ## The bug this type exists to kill
///
/// ``AppLockController/isLockEnabled``'s setter persists unconditionally, with no
/// verification of any kind. A `Toggle` bound straight to it arms the lock on a
/// mis-tap, or on a device that cannot satisfy it, and the user discovers either at
/// the *next launch* — which is exactly when they are least able to do anything
/// about it. So the flow here is: ask first, persist only on success.
///
/// ## Why it calls the authenticator directly instead of `controller.authenticate()`
///
/// This is the trap, and it is worth spelling out because the wrong version looks
/// obviously right. `AppLockController.authenticate()` is *the unlock flow*: both
/// its `.cancelled` and its `.failed` arms end with
/// `phase = isLockEnabled ? .locked : .unlocked`. So "set the preference, then call
/// `authenticate()` to confirm it" means a user who taps **Cancel** on a settings
/// toggle lands on `phase == .locked` — the lock screen slams over the entire app
/// because they declined to turn a switch on. Reordering the two statements does
/// not fix it either; it only changes which of the two bugs you get.
///
/// This view model therefore talks to ``BiometricAuthenticating`` directly, writes
/// ``AppLockController/isLockEnabled`` only on `.success`, and **never writes
/// `AppLockController.phase` at all**. Arming takes effect at the next background,
/// which is what the controller already documents.
///
/// ## Why availability is snapshotted rather than read in the view body
///
/// ``BiometricAuthenticating/availability`` is documented as *not* cached because
/// the answer genuinely changes while the app runs — a user can remove their device
/// passcode in iOS Settings and come straight back. A view body that read it
/// directly would query `LAContext` on every redraw, which is both wasteful and
/// non-deterministic mid-layout. So it is read into ``availability`` at
/// ``refreshAvailability()``, which the screen calls from `.task` and again on
/// every `.active` scene phase — the leaving-and-returning case being the ordinary
/// one, not the exotic one.
@Observable
@MainActor
final class AppLockSettingsViewModel {

    /// Shown by the system verbatim inside its own sheet.
    ///
    /// A complete sentence, and deliberately **different** from
    /// `AppLockController`'s unlock sentence. Reusing that one would have the sheet
    /// say "Confirm it's you to open your ledger." while the user is switching a
    /// setting on, which describes something that is not happening.
    ///
    /// Internal rather than private so a test can assert the prompt copy is the
    /// arming sentence and not the unlock one.
    static let armReason = "Confirm it's you before turning the app lock on."

    private let controller: AppLockController
    private let authenticator: any BiometricAuthenticating

    /// What the device could do the last time we asked. See the type-level note on
    /// why this is a snapshot.
    private(set) var availability: BiometricAvailability

    /// The knob's position.
    ///
    /// Written on `.success` and on disable, and **never** on `.cancelled` — which
    /// is what keeps a cancelled arm from leaving the switch stuck on. Deliberately
    /// a mirror of the preference rather than a read-through: the toggle's binding
    /// reads this, and a read-through to `controller.isLockEnabled` would flip the
    /// knob the instant the setter ran, before the outcome was known.
    private(set) var isLockOn: Bool

    /// Whether an arming attempt is in flight.
    ///
    /// Drives the row's in-flight title and doubles as the re-entrancy guard.
    private(set) var isArming = false

    /// A sentence for an ``ErrorBanner`` above the row, or `nil`.
    ///
    /// Only ever set by a genuine `.failed` outcome. A cancellation leaves it alone,
    /// on purpose — see ``requestEnable()``.
    private(set) var failureMessage: String?

    /// - Parameters:
    ///   - controller: The app-lock state machine. The only thing written on it is
    ///     ``AppLockController/isLockEnabled``.
    ///   - authenticator: The biometric seam, injected rather than reached for, so
    ///     tests and previews can script outcomes without a device.
    init(controller: AppLockController, authenticator: any BiometricAuthenticating) {
        self.controller = controller
        self.authenticator = authenticator
        self.availability = authenticator.availability
        self.isLockOn = controller.isLockEnabled
    }

    // MARK: - Derived presentation

    /// Whether the control may be operated at all.
    ///
    /// Note that a passcode-only device is *enabled*: `LocalAuthenticator` uses
    /// `.deviceOwnerAuthentication`, so `canEvaluatePolicy` succeeds whenever a
    /// device passcode exists, and the availability is `.available(.unknown)`.
    /// Treating `.unknown` as unavailable would withhold a feature that works.
    var isToggleEnabled: Bool {
        availability.isAvailable
    }

    /// Why the control is disabled, or `nil` when it is not.
    ///
    /// Rendered verbatim. ``BiometricAvailability`` carries a *display string*
    /// rather than an error code specifically so that exactly one place —
    /// `LocalAuthenticator` — knows about `LAError`; re-deriving or rewording the
    /// sentence here would be the second place, and the two would drift.
    var unavailableReason: String? {
        switch availability {
        case .available: return nil
        case .unavailable(let reason): return reason
        }
    }

    /// What the system will ask for: "Face ID", "Touch ID", "Optic ID", or
    /// "your passcode".
    ///
    /// Always from ``BiometryKind/displayName``, never hand-written. The names are
    /// Apple's own capitalisation and appear next to Apple's own sheet, where
    /// "FaceID" reads as a bug — and the `.unknown` case is the one that must say
    /// "your passcode" rather than guessing at a sensor the device does not have.
    var sensorName: String {
        availability.kind.displayName
    }

    /// The row's label.
    ///
    /// While an attempt is in flight the *title* changes rather than the control
    /// being disabled, so the row stays exactly where it is and at the same size
    /// instead of twitching every time the system sheet opens. Same reasoning, and
    /// deliberately the same words, as `LockScreenView.buttonTitle`.
    var toggleTitle: String {
        isArming ? "Waiting for you…" : "Require \(sensorName) to open Baseline"
    }

    /// The line under the row: either the reason it cannot be used, or what turning
    /// it on will actually do.
    ///
    /// One property rather than two, because the row has one slot and the two
    /// strings are mutually exclusive by construction.
    var footnote: String {
        if let unavailableReason {
            return unavailableReason
        }
        return "Baseline asks for \(sensorName) when you open it after it's been away."
    }

    // MARK: - Availability

    /// Re-reads what the device can do, and forces the preference off if it can no
    /// longer do it.
    ///
    /// ## Why the preference is forced off rather than merely greyed out
    ///
    /// Because a preference that survives the loss of every way to satisfy it is a
    /// preference that lies: the toggle would sit there reading "on" while nothing
    /// whatsoever protects the app. `AppLockController.bootstrap()` already applies
    /// exactly this rule at launch; this is the same rule at the only other moment
    /// it can be observed, rather than a second policy invented here.
    ///
    /// ## Why regaining availability does not re-arm
    ///
    /// The user never confirmed the lock on this device in its current state, and
    /// silently switching a security feature on because they visited iOS Settings
    /// is not a favour. The control simply becomes usable again.
    func refreshAvailability() {
        let current = authenticator.availability

        // Only on a genuine change, so the routine `.active` refresh does not wipe
        // a failure message the user has not read yet.
        if current != availability {
            failureMessage = nil
        }
        availability = current

        if !current.isAvailable, controller.isLockEnabled {
            controller.isLockEnabled = false
        }

        // Re-read rather than assigning `false` directly: the controller is the
        // authority on the preference, and this keeps the knob honest whether or
        // not the branch above ran.
        isLockOn = controller.isLockEnabled
    }

    // MARK: - Arming

    /// Asks the device to verify its owner, and only then arms the lock.
    ///
    /// Outcome handling, and why each branch differs:
    ///
    /// * `.success` → the preference is persisted through the controller, the knob
    ///   moves, and any stale failure clears.
    /// * `.cancelled` → **nothing at all**. Not persisted, knob unmoved, no banner.
    ///   Cancelling is a choice, not a failure — the same rule the lock screen
    ///   follows — and because ``isLockOn`` is only written on success, the knob
    ///   simply stays where it was rather than needing to be put back.
    /// * `.failed(message)` → nothing persisted, and the sentence goes in the
    ///   banner above the row.
    ///
    /// The two guards are both load-bearing. The first means an unavailable device
    /// raises no prompt at all — evaluating a policy the device cannot satisfy
    /// produces a system failure sheet we would then have to explain. The second is
    /// the re-entrancy guard: without it, a second tap while the sheet is up queues
    /// a second prompt behind the first, which is the same bug
    /// `AppLockController.authenticate()` guards against.
    func requestEnable() async {
        guard isToggleEnabled else { return }
        guard !isArming else { return }

        isArming = true
        failureMessage = nil

        let outcome = await authenticator.authenticate(reason: Self.armReason)

        switch outcome {
        case .success:
            // Through the controller, never `settings.appLockEnabled` directly: the
            // controller owns the observable mirror of this preference.
            controller.isLockEnabled = true
            isLockOn = true
            failureMessage = nil

        case .cancelled:
            break

        case .failed(let message):
            failureMessage = message
        }

        isArming = false
    }

    /// Switches the lock off. No authentication.
    ///
    /// ## Why turning it off is not protected
    ///
    /// Because there is nothing left to protect at that point. Anyone standing on
    /// this screen has already passed the lock and can read every balance in the
    /// app by tapping one tab. A second proof on the way out would add a sheet, add
    /// a failure path, and buy exactly nothing.
    ///
    /// ``AppLockController/isLockEnabled`` also unlocks the phase if it was
    /// `.locked`, which is what keeps the dead end closed: switching the feature off
    /// from behind the lock screen must not leave the lock screen up.
    func requestDisable() {
        controller.isLockEnabled = false
        isLockOn = false
        failureMessage = nil
    }

    /// Clears the banner. The banner is dismissible because the failure it reports
    /// is about one attempt, not about a condition that persists.
    func dismissFailure() {
        failureMessage = nil
    }
}
