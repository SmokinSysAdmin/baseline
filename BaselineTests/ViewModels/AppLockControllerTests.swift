import SwiftUI
import XCTest
@testable import Baseline

/// Behavioural tests for ``AppLockController``.
///
/// Every test here is fully deterministic and never touches real biometrics: the
/// authenticator is a double, the settings store is in memory, and no test depends
/// on what another one left behind.
///
/// Several of the guarantees under test are **absences** — returning to the
/// foreground must not prompt, going inactive must not lock — and an absence cannot
/// be proved from the phase alone, since the phase would look correct even if
/// nothing were wired up. Those tests assert on
/// ``StubAuthenticator/authenticateCallCount`` too.
@MainActor
final class AppLockControllerTests: XCTestCase {

    // MARK: - Helpers

    private func makeController(
        availability: BiometricAvailability = .available(.faceID),
        outcomes: [AuthOutcome] = [],
        fallbackOutcome: AuthOutcome = .success,
        appLockEnabled: Bool
    ) -> (AppLockController, StubAuthenticator, InMemorySettingsStore) {
        let authenticator = StubAuthenticator(availability: availability, outcomes: outcomes, fallbackOutcome: fallbackOutcome)
        let settings = InMemorySettingsStore(appLockEnabled: appLockEnabled)
        let controller = AppLockController(authenticator: authenticator, settings: settings)
        return (controller, authenticator, settings)
    }

    // MARK: - bootstrap

    func testBootstrapWithLockDisabledUnlocks() async {
        let (controller, authenticator, _) = makeController(appLockEnabled: false)

        await controller.bootstrap()

        XCTAssertEqual(controller.phase, .unlocked)
        XCTAssertEqual(
            authenticator.authenticateCallCount, 0,
            "bootstrap must never put a prompt on screen by itself"
        )
    }

    func testBootstrapWithLockEnabledAndBiometricsAvailableLocks() async {
        let (controller, authenticator, settings) = makeController(appLockEnabled: true)

        await controller.bootstrap()

        XCTAssertEqual(controller.phase, .locked)
        XCTAssertTrue(settings.appLockEnabled)
        XCTAssertEqual(authenticator.authenticateCallCount, 0)
    }

    /// The safety rule: a device that cannot verify its owner stays fully usable,
    /// and the preference is forced off so the settings screen stops claiming the
    /// app is protected.
    func testBootstrapWithLockEnabledButUnavailableStaysUsableAndForcesThePreferenceOff() async {
        let (controller, _, settings) = makeController(
            availability: .unavailable(reason: "Set a device passcode in Settings to turn on the app lock."),
            appLockEnabled: true
        )

        await controller.bootstrap()

        XCTAssertEqual(
            controller.phase, .unavailable,
            "no passcode means no way to unlock; locking here would deny the user their own data"
        )
        XCTAssertFalse(
            settings.appLockEnabled,
            "the persisted preference must be forced off, not left claiming protection"
        )
        XCTAssertFalse(controller.isLockEnabled)
    }

    // MARK: - authenticate

    func testAuthenticateSuccessUnlocksAndClearsTheFailureMessage() async {
        let (controller, authenticator, _) = makeController(
            outcomes: [.failed("Something went wrong."), .success],
            appLockEnabled: true
        )
        await controller.bootstrap()

        await controller.authenticate()
        XCTAssertNotNil(controller.lastFailureMessage)

        await controller.authenticate()

        XCTAssertEqual(controller.phase, .unlocked)
        XCTAssertNil(
            controller.lastFailureMessage,
            "a stale message would reappear the next time the app locked"
        )
        XCTAssertEqual(authenticator.authenticateCallCount, 2)
    }

    func testAuthenticateCancelledReturnsToLockedWithNoMessage() async {
        let (controller, _, _) = makeController(outcomes: [.cancelled], appLockEnabled: true)
        await controller.bootstrap()

        await controller.authenticate()

        XCTAssertEqual(controller.phase, .locked)
        XCTAssertNil(
            controller.lastFailureMessage,
            "cancelling is a choice, not a failure; it must not produce an error banner"
        )
    }

    func testACancelledAttemptCanBeRetried() async {
        let (controller, authenticator, _) = makeController(
            outcomes: [.cancelled, .success],
            appLockEnabled: true
        )
        await controller.bootstrap()

        await controller.authenticate()
        XCTAssertEqual(controller.phase, .locked)

        await controller.authenticate()

        XCTAssertEqual(controller.phase, .unlocked)
        XCTAssertEqual(authenticator.authenticateCallCount, 2)
    }

    func testAuthenticateFailedReturnsToLockedAndKeepsTheMessage() async {
        let message = "Face ID didn't recognise you. Try again."
        let (controller, _, _) = makeController(outcomes: [.failed(message)], appLockEnabled: true)
        await controller.bootstrap()

        await controller.authenticate()

        XCTAssertEqual(controller.phase, .locked)
        XCTAssertEqual(controller.lastFailureMessage, message)
    }

    /// The no-recovery lockout. The lock is armed, the user removes their device
    /// passcode while the app is backgrounded, and the real authenticator then fails
    /// its own `canEvaluatePolicy` guard. Sending that to `.locked` would be a dead
    /// end: every retry fails the same way, the settings screen that could switch the
    /// lock off is behind the lock, and Phase 1 has no export — the ledger would be
    /// reachable only by restoring the passcode or not at all.
    func testAuthenticateFailedWithAvailabilityGoneOpensTheAppAndForcesThePreferenceOff() async {
        let (controller, authenticator, settings) = makeController(
            outcomes: [.failed("Biometry is not available.")],
            appLockEnabled: true
        )
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .locked)

        authenticator.setAvailability(.unavailable(reason: "Set a device passcode in Settings to turn on the app lock."))
        await controller.authenticate()

        XCTAssertEqual(
            controller.phase, .unavailable,
            "a device that can no longer evaluate the policy must not hold the ledger hostage; staying .locked has no way out"
        )
        XCTAssertFalse(
            settings.appLockEnabled,
            "the persisted preference must be forced off, the same rule bootstrap() applies"
        )
        XCTAssertFalse(controller.isLockEnabled)
        XCTAssertNil(
            controller.lastFailureMessage,
            "the message describes a lock the user no longer has; carrying it into .unavailable would explain the wrong thing"
        )
    }

    /// The other half of the rule above: the escape hatch must not fire for an
    /// ordinary rejected face or fingerprint, which is by far the common `.failed`.
    /// If it over-triggered, one bad look would silently disarm the lock.
    func testAuthenticateFailedWithAvailabilityIntactStillStaysLocked() async {
        let message = "Face ID didn't recognise you. Try again."
        let (controller, _, settings) = makeController(outcomes: [.failed(message)], appLockEnabled: true)
        await controller.bootstrap()

        await controller.authenticate()

        XCTAssertEqual(
            controller.phase, .locked,
            "a rejected face is not a missing passcode; it must not open the app"
        )
        XCTAssertEqual(controller.lastFailureMessage, message)
        XCTAssertTrue(
            settings.appLockEnabled,
            "an ordinary failed attempt must never disarm the lock the user asked for"
        )
    }

    // MARK: - Scene phase

    func testBackgroundLocksAnUnlockedApp() async {
        let (controller, _, _) = makeController(outcomes: [.success], appLockEnabled: true)
        await controller.bootstrap()
        await controller.authenticate()
        XCTAssertEqual(controller.phase, .unlocked)

        controller.handleScenePhase(.background)

        XCTAssertEqual(controller.phase, .locked)
    }

    /// The anti-loop guarantee. `.inactive` fires when the Face ID sheet itself
    /// appears, when Control Center is pulled down, and when a notification banner
    /// arrives; locking there means prompt → inactive → lock → prompt, forever.
    func testInactiveDoesNotLockAnUnlockedApp() async {
        let (controller, authenticator, _) = makeController(outcomes: [.success], appLockEnabled: true)
        await controller.bootstrap()
        await controller.authenticate()

        controller.handleScenePhase(.inactive)

        XCTAssertEqual(
            controller.phase, .unlocked,
            ".inactive must never lock: the privacy cover handles that window, not the lock"
        )
        XCTAssertEqual(authenticator.authenticateCallCount, 1)
    }

    /// The no-double-prompt rule. The lock screen's `.task` asks for
    /// authentication; `.active` must not ask a second time. Asserting the call
    /// count is the point — the phase alone would look right either way.
    func testActiveWhileLockedDoesNotPrompt() async {
        let (controller, authenticator, _) = makeController(appLockEnabled: true)
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .locked)
        XCTAssertEqual(authenticator.authenticateCallCount, 0)

        controller.handleScenePhase(.active)

        XCTAssertEqual(controller.phase, .locked)
        XCTAssertEqual(
            authenticator.authenticateCallCount, 0,
            ".active must not start an attempt; the lock screen's .task owns that"
        )
    }

    func testBackgroundWhileUnavailableStaysUnavailable() async {
        let (controller, _, _) = makeController(
            availability: .unavailable(reason: "This device doesn't offer biometric unlock."),
            appLockEnabled: true
        )
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .unavailable)

        controller.handleScenePhase(.background)

        XCTAssertEqual(
            controller.phase, .unavailable,
            "never lock a device that has no way to unlock"
        )
    }

    /// Availability regained, then the lock armed — the direction the other
    /// availability tests never exercise. The app launches on a device with no
    /// passcode, so `bootstrap()` lands on `.unavailable` and forces the preference
    /// off. The user then sets a device passcode and comes back, and arms the lock
    /// from the privacy screen, which writes ``AppLockController/isLockEnabled`` and
    /// nothing else — it never writes `phase`, and `bootstrap()` does not re-run on
    /// foregrounding, so the phase is still `.unavailable` at that moment. A
    /// `guard phase != .unavailable` in ``AppLockController/handleScenePhase(_:)``
    /// swallowed exactly this: the toggle read on, the settings screen said the app
    /// was protected, and backgrounding never locked anything.
    func testArmingTheLockAfterAvailabilityIsRegainedLocksOnTheNextBackground() async {
        let (controller, authenticator, settings) = makeController(
            availability: .unavailable(reason: "Set a device passcode in Settings to turn on the app lock."),
            appLockEnabled: true
        )
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .unavailable)
        XCTAssertFalse(settings.appLockEnabled)

        authenticator.setAvailability(.available(.faceID))
        controller.isLockEnabled = true

        controller.handleScenePhase(.background)

        XCTAssertEqual(
            controller.phase, .locked,
            "arming the lock after a passcode is added must lock on the next background; a stale-phase guard left this .unavailable while the UI claimed the lock was on"
        )
    }

    /// The re-entrancy guard: the system sheet drags the scene through phase
    /// changes of its own, and reacting to them mid-attempt tears down the state the
    /// attempt is about to resolve into.
    func testScenePhaseChangeIsIgnoredWhileAuthenticating() async {
        let entered = expectation(description: "the attempt reached the authenticator")
        let authenticator = PausedAuthenticator(entered: entered)
        let settings = InMemorySettingsStore(appLockEnabled: true)
        let controller = AppLockController(authenticator: authenticator, settings: settings)
        await controller.bootstrap()

        let attempt = Task { await controller.authenticate() }
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertEqual(controller.phase, .authenticating)

        controller.handleScenePhase(.background)
        XCTAssertEqual(
            controller.phase, .authenticating,
            "a scene-phase change must not disturb an attempt that is already in flight"
        )

        authenticator.finish(with: .success)
        await attempt.value
        XCTAssertEqual(controller.phase, .unlocked)
        XCTAssertEqual(authenticator.authenticateCallCount, 1)
    }

    // MARK: - isLockEnabled

    func testDisablingTheLockWhileLockedUnlocksAndPersists() async {
        let (controller, _, settings) = makeController(appLockEnabled: true)
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .locked)

        controller.isLockEnabled = false

        XCTAssertEqual(
            controller.phase, .unlocked,
            "leaving the lock screen up after the feature is switched off is a dead end"
        )
        XCTAssertFalse(settings.appLockEnabled)
    }

    func testEnablingTheLockPersistsAndTakesEffectOnTheNextBackground() async {
        let (controller, _, settings) = makeController(appLockEnabled: false)
        await controller.bootstrap()

        controller.isLockEnabled = true

        XCTAssertTrue(settings.appLockEnabled)
        XCTAssertEqual(
            controller.phase, .unlocked,
            "arming the lock must not throw up the lock screen on the user mid-session"
        )

        controller.handleScenePhase(.background)

        XCTAssertEqual(controller.phase, .locked)
    }
}

/// An authenticator that parks inside an attempt until the test releases it.
///
/// ``StubAuthenticator`` returns immediately, which is what almost every test wants
/// — but it makes the `.authenticating` phase unobservable, and one rule is
/// specifically about what happens *during* an attempt. This double suspends on a
/// continuation instead, so the test can assert on the intermediate state and then
/// resolve the attempt on demand. `@unchecked Sendable` for the same reason as
/// ``StubAuthenticator``: mutable state by design, driven from one logical thread.
private final class PausedAuthenticator: BiometricAuthenticating, @unchecked Sendable {

    let availability: BiometricAvailability

    private(set) var authenticateCallCount = 0
    private var pending: CheckedContinuation<AuthOutcome, Never>?
    private let entered: XCTestExpectation

    init(availability: BiometricAvailability = .available(.faceID), entered: XCTestExpectation) {
        self.availability = availability
        self.entered = entered
    }

    func authenticate(reason: String) async -> AuthOutcome {
        authenticateCallCount += 1
        return await withCheckedContinuation { (continuation: CheckedContinuation<AuthOutcome, Never>) in
            pending = continuation
            entered.fulfill()
        }
    }

    /// Resolves the parked attempt. One `resume` only: `pending` is cleared first.
    func finish(with outcome: AuthOutcome) {
        let continuation = pending
        pending = nil
        continuation?.resume(returning: outcome)
    }
}
