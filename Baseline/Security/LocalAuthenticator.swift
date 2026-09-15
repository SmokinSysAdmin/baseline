import Foundation
import LocalAuthentication

/// The real ``BiometricAuthenticating``: a wrapper over `LAContext`.
///
/// Four decisions in here are not obvious, and each one closes a specific failure
/// that is easy to ship and hard to notice. They are documented at the member
/// they apply to, and summarised here.
///
/// 1. **`LAPolicy.deviceOwnerAuthentication`, never
///    `.deviceOwnerAuthenticationWithBiometrics`** — see ``policy``.
/// 2. **The context is stored, but replaced with a fresh instance per attempt** —
///    see ``authenticate(reason:)``.
/// 3. **`biometryType` is only meaningful after `canEvaluatePolicy`** — see
///    ``availability``.
/// 4. **The completion handler is bridged to `async` with exactly one `resume`** —
///    see ``authenticate(reason:)``.
///
/// ## The usage-description string lives in build settings
///
/// This project has no `Info.plist` file; it is `INFOPLIST_KEY_*` only, and
/// `INFOPLIST_KEY_NSFaceIDUsageDescription` is already set in
/// `Baseline.xcodeproj`. That is not a nicety: a missing `NSFaceIDUsageDescription`
/// makes the *first* Face ID evaluation kill the process outright, so the failure
/// looks like a crash on unlock rather than like a missing string. Do not add an
/// `Info.plist` to satisfy it — the validator rejects stray plists in a
/// synchronized folder, and the key is already where it belongs.
///
/// ## Why `@unchecked Sendable`
///
/// ``BiometricAuthenticating`` requires `Sendable`, and `LAContext` is not
/// `Sendable` — it is a mutable Objective-C object. The conformance is therefore
/// unchecked, and the reason it is *safe* is narrow and worth stating: the stored
/// context is written once per attempt from the caller's context, immediately
/// copied into a local, and only the local is ever handed to the framework. No
/// two attempts share a context, and nothing outside this file can reach one.
final class LocalAuthenticator: BiometricAuthenticating, @unchecked Sendable {

    /// The evaluation policy, and the single most consequential choice in this
    /// file.
    ///
    /// `.deviceOwnerAuthentication` means "verify the device owner", and the
    /// system decides how: it offers the enrolled biometric first and falls back
    /// to the **device passcode** on its own when biometry is unenrolled,
    /// unavailable, or locked out after repeated failures.
    ///
    /// `.deviceOwnerAuthenticationWithBiometrics` is the tempting alternative and
    /// it is the wrong one here. It fails outright in all of those cases, which
    /// leaves this app owning a custom fallback path — a second prompt, a custom
    /// PIN screen, a "you are locked out" state — and Phase 1 of this app has no
    /// app-level PIN to fall back *to*. The consequence would be a user whose
    /// Face ID stopped recognising them (sunglasses, a new beard, five failed
    /// attempts) being permanently shut out of **their own financial records**
    /// stored on their own device, with no recovery short of deleting the app and
    /// losing the data.
    ///
    /// So: no custom fallback UI to build, no lockout state to model, and no way
    /// for this feature to destroy the data it is protecting. The cost is that
    /// someone who knows the device passcode can get in — which is exactly the
    /// same guarantee the device itself makes, and an honest one to inherit.
    private static let policy: LAPolicy = .deviceOwnerAuthentication

    /// The context for the *current* attempt.
    ///
    /// Held as a property rather than created purely locally because an
    /// `LAContext` that deallocates while an evaluation is still in flight has a
    /// history of odd runtime behaviour — a callback that never arrives, or one
    /// that arrives against a dead object. Keeping a strong reference on `self`
    /// for the lifetime of the attempt removes that class of problem entirely.
    ///
    /// The other half of the reasoning is in ``authenticate(reason:)``: it is
    /// *replaced*, not reused.
    private var context: LAContext

    init() {
        self.context = LAContext()
    }

    // MARK: - Availability

    /// Whether the device can verify its owner, and with which sensor.
    ///
    /// ## The gotcha this method exists to contain
    ///
    /// `LAContext.biometryType` is **not populated until `canEvaluatePolicy` has
    /// been called on that context**. Read straight after `LAContext()` it is
    /// `.none`, on a device with Face ID enrolled and working. Code that checks
    /// `biometryType` to decide whether to *bother* calling `canEvaluatePolicy`
    /// therefore concludes "no biometrics" on every device in the world, and the
    /// bug survives review because the code reads perfectly.
    ///
    /// The order below is the only correct one: evaluate the policy check first,
    /// then read `biometryType` from the same context.
    ///
    /// Note that a device with **no biometrics but a passcode set** answers `true`
    /// here, with `biometryType == .none`. That is reported as
    /// `.available(.unknown)` rather than as unavailable, and it is right: the
    /// chosen policy really can verify that user, just with a passcode.
    var availability: BiometricAvailability {
        let probe = context
        var error: NSError?

        guard probe.canEvaluatePolicy(Self.policy, error: &error) else {
            return .unavailable(reason: Self.unavailableReason(from: error))
        }

        return .available(Self.kind(from: probe.biometryType))
    }

    // MARK: - Authentication

    /// Asks the system to verify the device owner.
    ///
    /// ## A fresh context per attempt
    ///
    /// The first statement replaces ``context`` with a brand-new `LAContext`. An
    /// `LAContext` **caches a successful evaluation**: ask the same context a
    /// second time inside its reuse window and it returns success immediately,
    /// without showing a prompt and without looking at anyone's face. For a login
    /// screen that is a convenience; for an app lock that re-arms every time the
    /// app is backgrounded it is a silent hole — the app would appear to re-auth
    /// on every return while actually waving the user through. Assigning a new
    /// instance at the top of every attempt makes each attempt real.
    ///
    /// (`touchIDAuthenticationAllowableReuseDuration` exists to *widen* that
    /// window deliberately. It is left alone: the default is short, but the fix
    /// for "must never be cached" is a new context, not a tuned cache.)
    ///
    /// ## Exactly one `resume`, guaranteed structurally
    ///
    /// Resuming a continuation twice is not an error to be handled — it traps and
    /// kills the process. The guarantee here is structural rather than defensive:
    /// there is **one** `resume` statement in this function, it is the only
    /// statement in the reply closure, `evaluatePolicy` invokes that closure
    /// exactly once, and no path can invoke it zero times because the early
    /// `canEvaluatePolicy` return happens *before* the continuation is created.
    /// There is no flag to get wrong and no second exit from the closure.
    ///
    /// The completion-handler form of `evaluatePolicy` is used rather than any
    /// newer `async` spelling because it has been present and unchanged since iOS
    /// 8, which matters for a project that cannot compile locally.
    func authenticate(reason: String) async -> AuthOutcome {
        let attempt = LAContext()
        context = attempt

        // Checked again here rather than trusting a cached `availability`: the
        // user can revoke a passcode or exhaust biometry between bootstrap and
        // this call, and evaluating a policy the device cannot satisfy produces a
        // system prompt that fails for reasons we would then have to explain.
        var probeError: NSError?
        guard attempt.canEvaluatePolicy(Self.policy, error: &probeError) else {
            return .failed(Self.unavailableReason(from: probeError))
        }

        return await withCheckedContinuation { (continuation: CheckedContinuation<AuthOutcome, Never>) in
            attempt.evaluatePolicy(Self.policy, localizedReason: reason) { success, error in
                continuation.resume(returning: Self.outcome(success: success, error: error))
            }
        }
    }

    // MARK: - Mapping

    /// Maps the sensor enum onto the app's own vocabulary.
    ///
    /// `LABiometryType.none` is spelled out in full: unqualified `.none` inside a
    /// `switch` is the one place this enum reads ambiguously against
    /// `Optional.none`, and the compiler's disambiguation is not something to
    /// rely on in a file nobody can compile locally. `@unknown default` catches
    /// sensors added after this build.
    private static func kind(from type: LABiometryType) -> BiometryKind {
        switch type {
        case LABiometryType.faceID: return .faceID
        case LABiometryType.touchID: return .touchID
        case LABiometryType.opticID: return .opticID
        case LABiometryType.none: return .unknown
        @unknown default: return .unknown
        }
    }

    /// Turns the `(Bool, Error?)` reply into an ``AuthOutcome``.
    ///
    /// Cancellations map to ``AuthOutcome/cancelled`` — user, system (a call
    /// arrived) and app (we dismissed it) alike — because all three mean "not
    /// now", none of them is worth an error banner, and all three are retryable.
    /// Everything else becomes ``AuthOutcome/failed(_:)`` with a sentence written
    /// here rather than a raw `localizedDescription`, which tends toward
    /// "Application retry limit exceeded."
    ///
    /// The `default` branch is load-bearing: `LAError.Code` gains cases across
    /// releases, and an unknown code must degrade to a generic failure rather
    /// than block the build.
    private static func outcome(success: Bool, error: Error?) -> AuthOutcome {
        if success {
            return .success
        }

        guard let laError = error as? LAError else {
            // No error alongside `success == false` should not happen, but the
            // API's types allow it, and a silent `.success` here would be a
            // bypass. Fail closed.
            return .failed("Authentication didn't complete. Try again.")
        }

        switch laError.code {
        case .userCancel, .systemCancel, .appCancel:
            return .cancelled
        case .authenticationFailed:
            return .failed("We couldn't verify it was you. Try again.")
        case .passcodeNotSet:
            return .failed("Set a device passcode in Settings to use the app lock.")
        case .biometryNotAvailable:
            return .failed("Biometric unlock isn't available on this device.")
        case .biometryNotEnrolled:
            return .failed("No biometrics are set up. Enrol them in Settings, or use your passcode.")
        case .biometryLockout:
            return .failed("Too many attempts. Use your device passcode to unlock.")
        default:
            return .failed("Authentication didn't complete. Try again.")
        }
    }

    /// Explains a failed `canEvaluatePolicy` in language fit for a settings
    /// screen.
    ///
    /// `passcodeNotSet` gets its own sentence because it is the one case the user
    /// can actually fix, and because it is the case that drives
    /// ``AppLockController``'s deliberate decision to stay unlocked.
    private static func unavailableReason(from error: NSError?) -> String {
        guard let laError = error as? LAError else {
            return "This device can't verify who you are."
        }

        switch laError.code {
        case .passcodeNotSet:
            return "Set a device passcode in Settings to turn on the app lock."
        case .biometryNotEnrolled:
            return "No biometrics are set up on this device."
        case .biometryLockout:
            return "Biometrics are locked. Unlock the device with its passcode first."
        case .biometryNotAvailable:
            return "This device doesn't offer biometric unlock."
        default:
            return "This device can't verify who you are."
        }
    }
}
