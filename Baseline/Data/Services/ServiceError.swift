import Foundation

/// The single error type every repository and service in `Baseline/Data`
/// throws.
///
/// ## Why one type
/// A view model that has to `catch` three unrelated error types ends up with a
/// `catch` that stringifies whatever it got, which is how "The operation
/// couldn’t be completed. (SwiftDataError error 1.)" reaches a user. One
/// enumerated type means the UI can switch on a small, known set of outcomes
/// and always has something honest to display.
///
/// ## Why `message` is not a localized description on the error itself
/// `message` is a plain `String` property rather than a `LocalizedError`
/// conformance because the two have different audiences and the difference is
/// easy to lose: `localizedDescription` is what a generic `catch` logs, while
/// `message` is text this app has decided is safe to put in front of a person.
/// Keeping them separate stops an underlying store error's text — which can
/// contain file paths — from leaking into the UI just because someone used the
/// wrong property.
enum ServiceError: Error {

    /// A draft failed domain validation. Carries every error the validator
    /// produced, not just the first: an edit form highlights all bad fields at
    /// once, and discarding the rest here would make that impossible.
    case validationFailed([ValidationError])

    /// A record referenced by identity is not in the store — almost always
    /// because it was deleted while a screen still held its ID.
    case notFound(entity: String, id: UUID)

    /// The operation is legitimate to ask for but not allowed in this state,
    /// e.g. deleting the seeded system category. `reason` is user-facing.
    case refused(reason: String)

    /// A `fetch` failed. The underlying error is retained for logging but never
    /// shown.
    case fetchFailed(operation: String, underlying: Error)

    /// A `save` failed — see `ModelContext.saveOrThrow`. The underlying error is
    /// retained for logging but never shown.
    case saveFailed(operation: String, underlying: Error)

    /// Text this app is willing to show a person.
    ///
    /// Validation deliberately gets a *generic* sentence here rather than
    /// stitching the individual errors together. Which field is wrong, in what
    /// words, and in which language is a presentation decision that belongs to
    /// the form that owns those fields; it reads `validationErrors` and puts each
    /// one next to its own control, which is far more useful than a run-on
    /// sentence in an alert.
    var message: String {
        switch self {
        case .validationFailed:
            return "Some details still need fixing before this can be saved."
        case .notFound:
            return "That item is no longer available. It may have been deleted."
        case .refused(let reason):
            return reason
        case .fetchFailed:
            return "Couldn’t load your data. Please try again."
        case .saveFailed:
            return "Couldn’t save your change. Please try again."
        }
    }

    /// The validation errors this failure carries, or `[]` for every other case.
    ///
    /// Lets a form write `error.validationErrors` without a `switch`, and lets a
    /// form that receives a non-validation error fall through to `message`
    /// naturally.
    var validationErrors: [ValidationError] {
        switch self {
        case .validationFailed(let errors):
            return errors
        default:
            return []
        }
    }

    /// The underlying persistence error, when there is one, for logging only.
    var underlyingError: Error? {
        switch self {
        case .fetchFailed(_, let underlying), .saveFailed(_, let underlying):
            return underlying
        default:
            return nil
        }
    }

    /// Whether retrying the identical operation could plausibly succeed.
    ///
    /// A store failure may be transient (a locked store during a backup); a
    /// validation failure or a refusal never is, and offering "Try again" for
    /// one of those is worse than offering nothing.
    var isRetryable: Bool {
        switch self {
        case .fetchFailed, .saveFailed:
            return true
        case .validationFailed, .notFound, .refused:
            return false
        }
    }
}
