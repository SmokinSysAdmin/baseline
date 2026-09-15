import Foundation

/// The seam between the app-lock state machine and `LocalAuthentication`.
///
/// ## Why this protocol exists
///
/// Face ID cannot be exercised in a unit test. There is no way to make
/// `LAContext` succeed, fail, or be cancelled on demand, and a test that tried
/// would need a human face and a device. Yet the interesting logic is not the
/// authentication itself — it is everything around it: when the app locks, when
/// it must *not* re-prompt, what happens when the user cancels, what happens on a
/// device with no passcode at all. All of that is deterministic and all of it is
/// worth pinning down.
///
/// So the two-line-deep call into `LAContext` sits behind this protocol, the
/// state machine depends only on the protocol, and ``StubAuthenticator`` scripts
/// any sequence of outcomes a test wants. What remains untested is exactly the
/// part no test could reach.
///
/// ## Why nothing here throws
///
/// `authenticate(reason:)` returns an ``AuthOutcome`` instead of throwing. A
/// cancellation is a perfectly ordinary result of asking a user for permission,
/// and modelling it as a thrown error means every call site needs a `do/catch`
/// whose `catch` has to re-derive whether it is looking at a real problem or at
/// someone tapping Cancel. Returning a value makes the three outcomes a `switch`
/// the compiler checks for exhaustiveness.
///
/// ## Why `Sendable`
///
/// The state machine is `@MainActor`; the evaluation it awaits is not. The
/// authenticator therefore crosses an isolation boundary on every attempt, and
/// saying so in the protocol means conformers have to state how they are safe
/// rather than leaving it to chance.
protocol BiometricAuthenticating: Sendable {

    /// Whether the device can authenticate its owner right now, and with what.
    ///
    /// Synchronous because the underlying check is a local, cheap, non-blocking
    /// query — it puts nothing on screen and asks the user nothing.
    ///
    /// **Not cached.** The answer genuinely changes while the app is running: the
    /// user can enrol Face ID, remove their passcode, or trigger a biometry
    /// lockout in Settings and come straight back. Callers that need a stable
    /// value for a view body should read it once and store it, which is what
    /// ``AppLockController`` does at bootstrap.
    var availability: BiometricAvailability { get }

    /// Asks the device to verify its owner.
    ///
    /// - Parameter reason: Shown by the system inside its own sheet, below the
    ///   sensor prompt. It must be a complete sentence explaining what unlocking
    ///   gets the user — the system shows it verbatim and there is no way to
    ///   restyle it.
    /// - Returns: The outcome. Never throws, never traps.
    func authenticate(reason: String) async -> AuthOutcome
}
