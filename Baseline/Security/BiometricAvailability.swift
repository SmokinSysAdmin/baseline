import Foundation

/// Which biometric the device offers.
///
/// This is the app's own vocabulary, not `LABiometryType`. Keeping a separate
/// enum means the lock screen, the settings screen and the tests never import
/// `LocalAuthentication`, and a test can therefore claim the device has Face ID
/// on a machine that has none.
///
/// `unknown` covers two real situations that the UI must treat identically: a
/// device with no biometric sensor at all but a passcode set (an older iPad, a
/// simulator), and a future sensor this build has no case for. In both, the
/// honest label is "Unlock" rather than a guess.
enum BiometryKind: Equatable, Sendable {
    case faceID
    case touchID
    case opticID
    case unknown

    /// The user-facing name of the sensor, matching Apple's own capitalisation.
    ///
    /// Never invent a name here: the string appears next to the system's own
    /// Face ID sheet, and "FaceID" beside Apple's "Face ID" reads as a bug.
    var displayName: String {
        switch self {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        case .unknown: return "your passcode"
        }
    }

    /// A short verb phrase for a button or a sentence.
    var unlockPhrase: String {
        switch self {
        case .faceID, .touchID, .opticID: return "Unlock with \(displayName)"
        case .unknown: return "Unlock"
        }
    }
}

/// Whether the device can authenticate its owner at all, and how.
///
/// The `unavailable` reason is a **display string**, not an error code, and that
/// is deliberate. Every caller does the same thing with it — shows it to the
/// user — and an enum of reasons would mean a second `switch` somewhere in the
/// UI that has to stay in sync with `LAError`'s list. The one place that knows
/// about `LAError` is ``LocalAuthenticator``, and it is the one place that turns
/// codes into sentences.
enum BiometricAvailability: Equatable, Sendable {
    /// The device can authenticate its owner, with the given sensor. Note that
    /// a device-passcode-only device is still `available`, with kind
    /// ``BiometryKind/unknown`` — see ``LocalAuthenticator`` for why the policy
    /// is chosen that way.
    case available(BiometryKind)

    /// The device cannot authenticate its owner. The string explains why, in
    /// language fit for a settings screen.
    case unavailable(reason: String)

    /// Convenience for the common branch, so callers that only need the boolean
    /// do not have to write a `switch` with an unused payload.
    var isAvailable: Bool {
        switch self {
        case .available: return true
        case .unavailable: return false
        }
    }

    /// The sensor kind, or ``BiometryKind/unknown`` when unavailable.
    var kind: BiometryKind {
        switch self {
        case .available(let kind): return kind
        case .unavailable: return .unknown
        }
    }
}

/// The result of one authentication attempt.
///
/// ## Why three cases and not `Result<Void, Error>`
///
/// Because **cancelled is not a failure**, and the difference drives the UI.
/// A cancellation means the user chose not to authenticate right now: the correct
/// response is to stay locked quietly, leaving a retry button, with no error text
/// at all. A failure means something went wrong that the user should be told
/// about. Collapsing both into an `Error` guarantees that somewhere a "Face ID
/// failed" banner gets shown to someone who simply tapped Cancel.
///
/// There is also no `.lockedOut` case, because the chosen policy makes it
/// unreachable: repeated biometric failures fall through to the device passcode
/// rather than ending the attempt.
enum AuthOutcome: Equatable, Sendable {
    /// The owner was verified — by biometry or by the device passcode.
    case success
    /// The user, the system, or the app dismissed the prompt. Retryable, silent.
    case cancelled
    /// The attempt failed for a reason worth showing. The payload is a sentence
    /// ready to display, never a raw `NSError` description.
    case failed(String)
}
