import Foundation

/// Abstraction over "what time is it right now", so that every other type in
/// the app can be handed a clock instead of reaching for the ambient,
/// untestable `Date()`.
///
/// ## Why this exists
/// Nothing in `Baseline/Domain/` may call `Date()` directly. If domain code
/// called `Date()` inline, every test that touches "now" would be flaky (it
/// would pass or fail depending on the wall-clock second it happened to run)
/// and there would be no way to pin a test to "the last instant of February
/// in a leap year" or "one second before the US spring-forward transition".
/// Injecting a `DateProviding` value instead means production code uses
/// `SystemDateProvider` (backed by the real clock) while tests use
/// `FixedDateProvider` (backed by a literal, hand-computed `Date`).
protocol DateProviding: Sendable {
    /// The current instant, as seen by this provider.
    var now: Date { get }
}

/// The production `DateProviding` implementation: defers to the real system
/// clock. This is the **only** type in the codebase permitted to call
/// `Date()` directly -- every other type receives time via an injected
/// `DateProviding` value instead.
struct SystemDateProvider: DateProviding {
    init() {}

    var now: Date {
        Date()
    }
}

/// A `DateProviding` implementation that always returns the same, caller
/// supplied instant.
///
/// This is the workhorse of deterministic date/time tests: rather than
/// asserting "the range contains today" (which depends on when the test
/// happens to run), a test built on `FixedDateProvider` can assert "the
/// range contains 2027-03-15T12:00:00Z", a value that is identical on every
/// run, on every machine, forever.
struct FixedDateProvider: DateProviding {
    /// The instant this provider always reports as `now`.
    let fixedDate: Date

    init(fixedDate: Date) {
        self.fixedDate = fixedDate
    }

    var now: Date {
        fixedDate
    }
}
