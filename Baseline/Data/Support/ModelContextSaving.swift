import Foundation
import SwiftData

/// The two sanctioned ways to commit a `ModelContext`.
///
/// ## Why a helper at all
/// `ModelContext.save()` is `throws`, and the failure is not hypothetical: a
/// full disk, a store the OS has locked during a backup, or a validation
/// failure inside the persistence engine all surface here. The house rules
/// forbid `try!` and forbid silently swallowing an error, which leaves exactly
/// two honest shapes for a call site to want, and this file names both so no
/// service has to re-decide:
///
/// * `saveOrThrow()` — the default. Use it for anything the user initiated and
///   is waiting on (tapping *Save* on a transaction, deleting an account). The
///   error becomes a `ServiceError.saveFailed` the UI can put in front of the
///   user, and the caller's write is reported as having failed rather than
///   quietly appearing to succeed.
/// * `saveOrLog()` — the exception. Use it only for a *background* commit whose
///   failure must not become an alert, and only where losing the write is
///   genuinely tolerable because the work is recomputed on the next pass. The
///   recurring-posting catch-up is the motivating case: it runs on foreground
///   transition, the user did not ask for it, and a failed save simply means
///   the same occurrences are still outstanding next time. It still hands the
///   error back as a return value so the caller cannot pretend nothing
///   happened.
///
/// ## Why no `os.Logger`
/// This layer is restricted to `Foundation` + `SwiftData` by project rule, so
/// `saveOrLog` reports through `print` under `#if DEBUG` and, more importantly,
/// through its return value. Wiring a real logger is the app layer's job; it
/// can do so by checking the returned error.
extension ModelContext {

    /// Commits pending changes, translating any failure into a
    /// `ServiceError.saveFailed` so every service throws one error type.
    ///
    /// - Parameter operation: A short description of the write being
    ///   committed, carried into the error for diagnosis. Defaults to the
    ///   calling function, which is almost always the right label.
    func saveOrThrow(operation: String = #function) throws {
        do {
            try save()
        } catch {
            throw ServiceError.saveFailed(operation: operation, underlying: error)
        }
    }

    /// Commits pending changes and returns the failure instead of throwing.
    ///
    /// Returns `nil` on success. The result is deliberately
    /// `@discardableResult` *only* so a caller that has already decided the
    /// failure is tolerable does not need `_ =`; it is not an invitation to
    /// ignore it. Prefer `saveOrThrow()` unless the write is background work
    /// that will be retried.
    @discardableResult
    func saveOrLog(operation: String = #function) -> Error? {
        do {
            try save()
            return nil
        } catch {
            #if DEBUG
            print("[Baseline] ModelContext.save failed during \(operation): \(error)")
            #endif
            return error
        }
    }
}
