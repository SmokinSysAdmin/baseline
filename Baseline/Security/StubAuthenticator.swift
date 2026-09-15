import Foundation

/// A scripted ``BiometricAuthenticating`` for tests and previews.
///
/// ## Why this is in the app target and not the test target
///
/// Two reasons. SwiftUI previews compile as part of the app target and cannot see
/// test code, so a preview of ``AppLockGate`` or ``LockScreenView`` needs a
/// controller, which needs an authenticator, which cannot be the real one — a
/// preview must never put a Face ID sheet on screen. And it is reachable from
/// `BaselineTests` through `@testable import Baseline` either way, so putting it
/// here costs nothing and removes a duplicate.
///
/// It is also deliberately **not** wrapped in `#if DEBUG`. That would work — the
/// test target builds against the Debug configuration, so `@testable import`
/// would still see it — but it would mean the app target compiles a different set
/// of files in Release than in Debug, and the one build configuration nobody here
/// can run locally is the one that would break first. A few dozen inert lines in
/// the shipped binary is the cheaper trade.
///
/// ## Why `@unchecked Sendable`
///
/// It has mutable state — that is the whole point, it records calls. The
/// protocol requires `Sendable`, so the conformance is unchecked. Safe in
/// practice because every use is a test or a preview driving it from one logical
/// thread of execution: a `@MainActor` test awaits each call before inspecting
/// ``authenticateCallCount``, and the `await` is itself the ordering guarantee.
final class StubAuthenticator: BiometricAuthenticating, @unchecked Sendable {

    /// What the stub claims the device can do. `private(set)` plus
    /// ``setAvailability(_:)`` rather than a plain `var`, so a test that changes
    /// it mid-scenario reads as a deliberate event.
    private(set) var availability: BiometricAvailability

    /// Outcomes to return, in order. Consumed from the front.
    private var scriptedOutcomes: [AuthOutcome]

    /// Returned once ``scriptedOutcomes`` is empty.
    ///
    /// A fallback rather than a trap: the majority of tests care about one
    /// attempt and should not have to script the attempts they are not asserting
    /// on. Tests that care about exhaustion assert on ``authenticateCallCount``.
    private let fallbackOutcome: AuthOutcome

    /// How many times ``authenticate(reason:)`` has been called.
    ///
    /// This counter is what pins the no-double-prompt rule: several of the
    /// controller's guarantees are *absences* — returning to the foreground must
    /// not prompt — and an absence can only be asserted by showing the count did
    /// not move.
    private(set) var authenticateCallCount = 0

    /// The `reason` string from the most recent call, so a test can prove the
    /// user-facing prompt copy is actually passed through.
    private(set) var lastReason: String?

    init(
        availability: BiometricAvailability = .available(.faceID),
        outcomes: [AuthOutcome] = [],
        fallbackOutcome: AuthOutcome = .success
    ) {
        self.availability = availability
        self.scriptedOutcomes = outcomes
        self.fallbackOutcome = fallbackOutcome
    }

    func authenticate(reason: String) async -> AuthOutcome {
        authenticateCallCount += 1
        lastReason = reason

        if scriptedOutcomes.isEmpty {
            return fallbackOutcome
        }
        return scriptedOutcomes.removeFirst()
    }

    // MARK: - Test control

    /// Changes what the device claims to support, mid-scenario.
    func setAvailability(_ newValue: BiometricAvailability) {
        availability = newValue
    }

    /// Appends outcomes to the script.
    func enqueue(_ outcomes: AuthOutcome...) {
        scriptedOutcomes.append(contentsOf: outcomes)
    }

    /// Drops any unconsumed script and zeroes the counter.
    func reset() {
        scriptedOutcomes.removeAll()
        authenticateCallCount = 0
        lastReason = nil
    }
}
