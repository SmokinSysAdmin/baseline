import XCTest
@testable import Baseline

/// Behavioural tests for ``AppLockSettingsViewModel``.
///
/// ## The three bugs this file exists to keep dead
///
/// **1. A lock that silently sticks on.** `AppLockController.isLockEnabled`'s setter
/// persists unconditionally. A toggle wired straight to it arms the lock on a
/// mis-tap, or on a device that cannot satisfy it, and the user finds out at the
/// next launch. So the view model authenticates *first* and only writes the
/// preference on `.success`.
///
/// **2. Settings throwing the lock screen over the whole app.** The obvious way to
/// confirm an arm is `controller.authenticate()` — and it is the wrong one. Both its
/// `.cancelled` and `.failed` arms end with `phase = isLockEnabled ? .locked :
/// .unlocked`, so setting the preference and then calling it means a user who taps
/// Cancel is immediately staring at the lock screen. The view model therefore calls
/// the *authenticator* directly and never writes `AppLockController.phase` at all;
/// `testControllerPhaseIsUntouchedByACancelledArm` is the assertion that proves it.
///
/// **3. A toggle that claims protection the device can no longer provide.**
/// Availability is documented as *not* cached because it genuinely changes
/// mid-session — a user can remove their device passcode in iOS Settings and come
/// straight back. When that happens while the lock is armed, the preference is
/// forced off, mirroring `AppLockController.bootstrap()` rather than inventing a
/// second policy.
///
/// Nothing here touches real biometrics: the authenticator is a double and the
/// settings store is in memory, so no test depends on what another one left behind.
@MainActor
final class AppLockSettingsViewModelTests: XCTestCase {

    // MARK: - Helpers

    /// Returns the subject plus every double behind it, because most of the
    /// interesting assertions are about what was *persisted* and how many prompts
    /// were raised — neither of which is visible on the view model alone.
    private func makeSubject(
        availability: BiometricAvailability = .available(.faceID),
        outcomes: [AuthOutcome] = [],
        fallbackOutcome: AuthOutcome = .success,
        appLockEnabled: Bool = false
    ) -> (AppLockSettingsViewModel, StubAuthenticator, InMemorySettingsStore, AppLockController) {
        let authenticator = StubAuthenticator(
            availability: availability,
            outcomes: outcomes,
            fallbackOutcome: fallbackOutcome
        )
        let settings = InMemorySettingsStore(appLockEnabled: appLockEnabled)
        let controller = AppLockController(authenticator: authenticator, settings: settings)
        let viewModel = AppLockSettingsViewModel(controller: controller, authenticator: authenticator)
        return (viewModel, authenticator, settings, controller)
    }

    // MARK: - Availability snapshot

    func testFaceIDAvailabilityEnablesTheToggleAndNamesTheSensor() {
        let (viewModel, _, _, _) = makeSubject(availability: .available(.faceID))

        XCTAssertTrue(viewModel.isToggleEnabled)
        XCTAssertNil(viewModel.unavailableReason)
        XCTAssertEqual(viewModel.sensorName, "Face ID")
        XCTAssertTrue(
            viewModel.footnote.contains("Face ID"),
            "the footnote has to name the sensor the system will actually show; found \(viewModel.footnote)"
        )
    }

    /// The case that is easiest to get wrong. `LocalAuthenticator` uses
    /// `.deviceOwnerAuthentication`, so a device with **no enrolled biometrics but a
    /// passcode set** answers `canEvaluatePolicy == true` with `biometryType ==
    /// .none` — reported as `.available(.unknown)`. That is an *available* device,
    /// and the copy must promise a passcode rather than Face ID.
    func testPasscodeOnlyDevicesAreAvailableAndTheCopyNeverPromisesFaceID() {
        let (viewModel, _, _, _) = makeSubject(availability: .available(.unknown))

        XCTAssertTrue(
            viewModel.isToggleEnabled,
            "a passcode-only device can satisfy the lock; disabling the toggle here would withhold a feature that works"
        )
        XCTAssertNil(viewModel.unavailableReason)
        XCTAssertEqual(viewModel.sensorName, BiometryKind.unknown.displayName)
        XCTAssertTrue(
            viewModel.footnote.contains("your passcode"),
            "found \(viewModel.footnote)"
        )
        XCTAssertFalse(
            viewModel.footnote.contains("Face ID"),
            "promising Face ID on a device that has none is a promise the system will not keep"
        )
    }

    /// `BiometricAvailability` carries a **display string** precisely so that
    /// exactly one place in the app knows about `LAError`. Re-deriving or rewording
    /// the reason here would be that second place.
    func testAnUnavailableDeviceDisablesTheToggleAndShowsTheReasonVerbatim() {
        let reason = "Set a device passcode in Settings to turn on the app lock."
        let (viewModel, _, _, _) = makeSubject(availability: .unavailable(reason: reason))

        XCTAssertFalse(viewModel.isToggleEnabled)
        XCTAssertEqual(
            viewModel.unavailableReason, reason,
            "the reason is written for a settings screen by LocalAuthenticator; it must not be paraphrased here"
        )
        XCTAssertEqual(viewModel.footnote, reason)
        XCTAssertFalse(viewModel.isLockOn)
    }

    // MARK: - Arming

    func testASuccessfulArmPersistsThePreferenceExactlyOnce() async {
        let (viewModel, authenticator, settings, controller) = makeSubject(outcomes: [.success])

        await viewModel.requestEnable()

        XCTAssertTrue(settings.appLockEnabled)
        XCTAssertTrue(controller.isLockEnabled)
        XCTAssertTrue(viewModel.isLockOn)
        XCTAssertNil(viewModel.failureMessage)
        XCTAssertEqual(authenticator.authenticateCallCount, 1)
        XCTAssertFalse(viewModel.isArming)
    }

    /// The anti-stick-on test. Cancelling is a choice, not a failure: nothing is
    /// persisted, the knob stays where it was, and there is **no error banner** —
    /// the same rule the lock screen already follows.
    func testACancelledArmPersistsNothingAndShowsNoError() async {
        let (viewModel, authenticator, settings, controller) = makeSubject(outcomes: [.cancelled])

        await viewModel.requestEnable()

        XCTAssertFalse(
            settings.appLockEnabled,
            "a cancelled arm must not leave the lock switched on behind the user's back"
        )
        XCTAssertFalse(controller.isLockEnabled)
        XCTAssertFalse(
            viewModel.isLockOn,
            "isLockOn is only written on success, which is what keeps the knob from sticking"
        )
        XCTAssertNil(
            viewModel.failureMessage,
            "cancelling is not a failure; an error banner here is the single most common mistake in this flow"
        )
        XCTAssertEqual(authenticator.authenticateCallCount, 1)
    }

    func testAFailedArmPersistsNothingAndSurfacesTheMessage() async {
        let message = "We couldn't verify it was you. Try again."
        let (viewModel, _, settings, controller) = makeSubject(outcomes: [.failed(message)])

        await viewModel.requestEnable()

        XCTAssertFalse(settings.appLockEnabled)
        XCTAssertFalse(controller.isLockEnabled)
        XCTAssertFalse(viewModel.isLockOn)
        XCTAssertEqual(viewModel.failureMessage, message)
    }

    /// The reason the view model talks to the authenticator rather than to
    /// `AppLockController.authenticate()`: a settings toggle must never be able to
    /// slam the lock screen over the whole app.
    func testControllerPhaseIsUntouchedByACancelledArm() async {
        let (viewModel, _, _, controller) = makeSubject(outcomes: [.cancelled])
        XCTAssertEqual(controller.phase, .unlocked)

        await viewModel.requestEnable()

        XCTAssertEqual(
            controller.phase, .unlocked,
            "going through controller.authenticate() would end this test on .locked — a lock screen raised by a settings tap"
        )
    }

    func testControllerPhaseIsUntouchedByASuccessfulArm() async {
        let (viewModel, _, _, controller) = makeSubject(outcomes: [.success])

        await viewModel.requestEnable()

        XCTAssertEqual(
            controller.phase, .unlocked,
            "arming takes effect at the next background, not by locking the user out mid-session"
        )
    }

    /// A second tap landing while the system sheet is already up must be absorbed,
    /// not queued behind the first — the same guard `AppLockController.authenticate()`
    /// carries, for the same reason.
    func testOverlappingArmRequestsRaiseOnlyOnePrompt() async {
        let entered = expectation(description: "the arming attempt reached the authenticator")
        let authenticator = PausedArmingAuthenticator(entered: entered)
        let settings = InMemorySettingsStore(appLockEnabled: false)
        let controller = AppLockController(authenticator: authenticator, settings: settings)
        let viewModel = AppLockSettingsViewModel(controller: controller, authenticator: authenticator)

        let first = Task { await viewModel.requestEnable() }
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertTrue(viewModel.isArming)

        await viewModel.requestEnable()
        XCTAssertEqual(
            authenticator.authenticateCallCount, 1,
            "a second tap during an in-flight attempt must be absorbed, not queued behind the first sheet"
        )

        authenticator.finish(with: .success)
        await first.value

        XCTAssertTrue(settings.appLockEnabled)
        XCTAssertFalse(viewModel.isArming)
        XCTAssertEqual(authenticator.authenticateCallCount, 1)
    }

    /// An unavailable device must not raise a prompt at all. The toggle is disabled
    /// in the UI, but the guard lives in the view model because a disabled control
    /// is a presentation detail and this rule is not.
    func testArmingIsRefusedOutrightWhenTheDeviceCannotAuthenticate() async {
        let (viewModel, authenticator, settings, _) = makeSubject(
            availability: .unavailable(reason: "This device doesn't offer biometric unlock.")
        )

        await viewModel.requestEnable()

        XCTAssertEqual(
            authenticator.authenticateCallCount, 0,
            "prompting on a device that cannot answer produces a failure sheet we would then have to explain"
        )
        XCTAssertFalse(settings.appLockEnabled)
        XCTAssertFalse(viewModel.isLockOn)
    }

    /// The system renders `reason` verbatim below the sensor prompt, so it has to
    /// describe *this* action. Reusing the unlock sentence would have the sheet say
    /// "Confirm it's you to open your ledger." while the user is turning a setting
    /// on.
    func testTheArmingPromptExplainsArmingRatherThanUnlocking() async {
        let (viewModel, authenticator, _, _) = makeSubject(outcomes: [.success])

        await viewModel.requestEnable()

        XCTAssertEqual(authenticator.lastReason, AppLockSettingsViewModel.armReason)
        XCTAssertNotEqual(
            authenticator.lastReason, "Confirm it's you to open your ledger.",
            "that is AppLockController's unlock sentence; the sheet must say what is actually happening"
        )
        XCTAssertTrue(
            AppLockSettingsViewModel.armReason.hasSuffix("."),
            "the system shows this verbatim, so it has to be a complete sentence"
        )
    }

    /// A failure from one attempt must not outlive the next one, or the banner
    /// reappears above a toggle that just worked.
    func testARetryAfterAFailureClearsTheOldMessage() async {
        let (viewModel, _, settings, _) = makeSubject(outcomes: [.failed("Nope."), .success])

        await viewModel.requestEnable()
        XCTAssertNotNil(viewModel.failureMessage)

        await viewModel.requestEnable()

        XCTAssertNil(viewModel.failureMessage)
        XCTAssertTrue(settings.appLockEnabled)
    }

    // MARK: - Disarming

    /// No second proof on the way out. Anyone who reached this screen is already
    /// past the lock and can see every balance in the app, so asking again buys
    /// nothing and costs a sheet.
    func testDisarmingPersistsWithoutAskingForAuthentication() {
        let (viewModel, authenticator, settings, controller) = makeSubject(appLockEnabled: true)
        XCTAssertTrue(viewModel.isLockOn)

        viewModel.requestDisable()

        XCTAssertFalse(settings.appLockEnabled)
        XCTAssertFalse(controller.isLockEnabled)
        XCTAssertFalse(viewModel.isLockOn)
        XCTAssertNil(viewModel.failureMessage)
        XCTAssertEqual(
            authenticator.authenticateCallCount, 0,
            "a proof on the way out adds friction and protects nothing that is not already on screen"
        )
    }

    /// `AppLockController.isLockEnabled` unlocks the phase when the feature is
    /// switched off while locked. Without that, switching the lock off from behind
    /// the lock screen would leave the lock screen up with no way out.
    func testDisarmingWhileLockedLeavesTheAppUnlocked() async {
        let (viewModel, _, _, controller) = makeSubject(appLockEnabled: true)
        await controller.bootstrap()
        XCTAssertEqual(controller.phase, .locked)

        viewModel.requestDisable()

        XCTAssertEqual(
            controller.phase, .unlocked,
            "leaving the lock screen up after the feature is off is a dead end with no way back"
        )
    }

    // MARK: - Availability changes mid-session

    /// The user walks to iOS Settings, removes their passcode, and comes back. The
    /// toggle must stop claiming protection that no longer exists — the same rule
    /// `AppLockController.bootstrap()` applies at launch, applied here at
    /// `.scenePhase == .active`.
    func testLosingAvailabilityWhileArmedForcesThePreferenceOff() {
        let (viewModel, authenticator, settings, controller) = makeSubject(appLockEnabled: true)
        XCTAssertTrue(viewModel.isLockOn)

        let reason = "Set a device passcode in Settings to turn on the app lock."
        authenticator.setAvailability(.unavailable(reason: reason))
        viewModel.refreshAvailability()

        XCTAssertFalse(
            settings.appLockEnabled,
            "a preference that survives the loss of every way to satisfy it is a preference that lies"
        )
        XCTAssertFalse(controller.isLockEnabled)
        XCTAssertFalse(viewModel.isLockOn)
        XCTAssertFalse(viewModel.isToggleEnabled)
        XCTAssertEqual(viewModel.unavailableReason, reason)
    }

    /// And back again: the control becomes usable, the reason clears, and the lock
    /// is **not** silently re-armed. Re-arming without asking would turn a trip to
    /// iOS Settings into a feature the user never switched on.
    func testRegainingAvailabilityReEnablesTheControlWithoutReArming() {
        let (viewModel, authenticator, settings, _) = makeSubject(appLockEnabled: true)

        authenticator.setAvailability(.unavailable(reason: "No biometrics are set up on this device."))
        viewModel.refreshAvailability()
        XCTAssertFalse(settings.appLockEnabled)

        authenticator.setAvailability(.available(.faceID))
        viewModel.refreshAvailability()

        XCTAssertTrue(viewModel.isToggleEnabled)
        XCTAssertNil(viewModel.unavailableReason)
        XCTAssertFalse(
            settings.appLockEnabled,
            "re-arming on the user's behalf would switch on a feature they never confirmed"
        )
        XCTAssertFalse(viewModel.isLockOn)
    }

    /// A refresh on a device that was never armed must change nothing at all — the
    /// ordinary case, run on every foreground.
    func testRefreshingAvailabilityOnAnUnarmedDeviceIsANoOp() {
        let (viewModel, authenticator, settings, _) = makeSubject(appLockEnabled: false)

        viewModel.refreshAvailability()

        XCTAssertFalse(settings.appLockEnabled)
        XCTAssertFalse(viewModel.isLockOn)
        XCTAssertTrue(viewModel.isToggleEnabled)
        XCTAssertEqual(
            authenticator.authenticateCallCount, 0,
            "refreshing availability is a cheap local query; it must never put a sheet on screen"
        )
    }

    // MARK: - In-flight presentation

    /// The row's label changes instead of the control being disabled, so the layout
    /// does not twitch every time the system sheet opens. Same reasoning as
    /// `LockScreenView.buttonTitle`.
    func testTheRowTitleChangesWhileAnAttemptIsInFlight() async {
        let entered = expectation(description: "the arming attempt reached the authenticator")
        let authenticator = PausedArmingAuthenticator(entered: entered)
        let settings = InMemorySettingsStore(appLockEnabled: false)
        let controller = AppLockController(authenticator: authenticator, settings: settings)
        let viewModel = AppLockSettingsViewModel(controller: controller, authenticator: authenticator)

        let idleTitle = viewModel.toggleTitle
        let attempt = Task { await viewModel.requestEnable() }
        await fulfillment(of: [entered], timeout: 2)

        XCTAssertNotEqual(viewModel.toggleTitle, idleTitle)

        authenticator.finish(with: .success)
        await attempt.value

        XCTAssertEqual(viewModel.toggleTitle, idleTitle)
    }
}

/// An authenticator that parks inside an attempt until the test releases it.
///
/// ``StubAuthenticator`` returns immediately, which is what almost every test here
/// wants — but it makes the in-flight window unobservable, and two rules are
/// specifically about what happens *during* an attempt. Named distinctly from the
/// equivalent double in `AppLockControllerTests` so a reader grepping for either
/// lands in the right file. `@unchecked Sendable` for the same reason as
/// ``StubAuthenticator``: mutable state by design, driven from one logical thread.
private final class PausedArmingAuthenticator: BiometricAuthenticating, @unchecked Sendable {

    let availability: BiometricAvailability

    private(set) var authenticateCallCount = 0
    private(set) var lastReason: String?
    private var pending: CheckedContinuation<AuthOutcome, Never>?
    private let entered: XCTestExpectation

    init(availability: BiometricAvailability = .available(.faceID), entered: XCTestExpectation) {
        self.availability = availability
        self.entered = entered
    }

    func authenticate(reason: String) async -> AuthOutcome {
        authenticateCallCount += 1
        lastReason = reason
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
