import Foundation

/// A span of time expressed as `start <= d < end`: **half-open**, inclusive
/// of `start`, exclusive of `end`.
///
/// ## Why half-open, prominently
/// This is the single most important property of this type. If ranges were
/// closed on both ends (`start <= d <= end`), then the `end` instant of one
/// month and the `start` instant of the next month would be the exact same
/// instant (midnight on the 1st), and a transaction recorded at that instant
/// would belong to *both* months' ranges -- double-counted in any report
/// that sums "this month" and "next month" separately. Half-open ranges
/// tile the timeline perfectly: every instant belongs to exactly one
/// adjacent range, never zero and never two. This is why
/// `DateRangeFactory` builds every scope (week/month/year) as half-open,
/// and why `MonthKey.dateInterval(calendar:)` is defined the same way.
struct DateRange: Equatable, Sendable {
    /// The first instant included in the range.
    let start: Date

    /// The first instant **not** included in the range. May equal `start`
    /// (a zero-width range, which contains nothing) but is not required to
    /// be after it.
    let end: Date

    init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// Whether `date` falls within `start..<end`.
    ///
    /// ## Behavior when `end < start`
    /// This is not guarded against or trapped on: with `end` before
    /// `start`, `start <= date` and `date < end` can never both be true for
    /// any `date`, so `contains` simply and correctly returns `false` for
    /// every input. Constructing such a range is almost certainly a caller
    /// bug (e.g. subtracting instead of adding when computing an interval),
    /// but this type has no way to know whether that inversion was
    /// intentional (a deliberately empty/invalid range), so it degrades to
    /// "contains nothing" rather than crashing.
    func contains(_ date: Date) -> Bool {
        start <= date && date < end
    }
}
