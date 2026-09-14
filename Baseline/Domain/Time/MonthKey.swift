import Foundation

/// A calendar month, identified by year and 1-based month number, decoupled
/// from any particular day-of-month or time-of-day.
///
/// Budgets, recurring transactions and monthly insights all key off "which
/// month", not "which instant" -- `MonthKey` exists so that concept has a
/// single, comparable, hashable, `Codable` identity instead of every call
/// site improvising with a `Date` truncated to the first of the month (which
/// is easy to get subtly wrong around year boundaries and DST).
struct MonthKey: Hashable, Codable, Sendable {
    /// The calendar year, e.g. `2027`. Not range-restricted: any `Int` a
    /// `Calendar` can represent is valid.
    let year: Int

    /// The 1-based month number, always normalized to the `1...12` range.
    let month: Int

    /// Creates a key directly from a year and month number.
    ///
    /// ## Why clamp rather than crash or fail
    /// An out-of-range `month` (e.g. `0` or `13`) here almost always means a
    /// caller made an off-by-one error while hand-rolling month arithmetic
    /// instead of using `.next`/`.previous` (which always produce values in
    /// range). Clamping to `1...12` rather than trapping keeps this
    /// initializer non-failable and keeps a single malformed value from
    /// crashing an entire budgeting screen; it is a defensive fallback, not
    /// the intended way to move between months. Callers that need correct
    /// rollover behavior (December to January and back) must use `.next`
    /// and `.previous`, never construct a key with `month: 13`.
    init(year: Int, month: Int) {
        self.year = year
        self.month = Self.clampedMonth(month)
    }

    /// Derives the key for the month containing `date`, as measured in
    /// `calendar`. `calendar` is required explicitly (never `.current`) so
    /// the result is deterministic and testable.
    init(date: Date, calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month], from: date)
        // `.year` and `.month` are always populated by `dateComponents` when
        // requested, but `Calendar`'s API models the return type as
        // optional; falling back to `1` for a hypothetically-missing month
        // keeps this initializer non-failable without ever producing an
        // out-of-range value.
        self.year = components.year ?? 0
        self.month = Self.clampedMonth(components.month ?? 1)
    }

    private static func clampedMonth(_ month: Int) -> Int {
        min(max(month, 1), 12)
    }

    /// The month immediately following this one, correctly rolling
    /// December of any year over into January of the next year.
    var next: MonthKey {
        month == 12 ? MonthKey(year: year + 1, month: 1) : MonthKey(year: year, month: month + 1)
    }

    /// The month immediately preceding this one, correctly rolling January
    /// of any year back into December of the previous year.
    var previous: MonthKey {
        month == 1 ? MonthKey(year: year - 1, month: 12) : MonthKey(year: year, month: month - 1)
    }

    /// The half-open `DateRange` spanning every instant in this month, from
    /// local midnight on day 1 up to (but not including) local midnight on
    /// day 1 of the following month. Returns `nil` only if `calendar` cannot
    /// represent the requested date (not expected for the Gregorian
    /// calendar within any realistic year range).
    func dateInterval(calendar: Calendar) -> DateRange? {
        var startComponents = DateComponents()
        startComponents.year = year
        startComponents.month = month
        startComponents.day = 1
        guard let start = calendar.date(from: startComponents),
              let end = calendar.date(byAdding: .month, value: 1, to: start)
        else {
            return nil
        }
        return DateRange(start: start, end: end)
    }

    /// Whether `date` falls within this month, per the half-open
    /// `dateInterval(calendar:)`. Returns `false` if the interval itself
    /// could not be computed.
    func contains(_ date: Date, calendar: Calendar) -> Bool {
        dateInterval(calendar: calendar)?.contains(date) ?? false
    }
}

/// Orders keys chronologically: by year first, then by month within a year.
/// December 2026 is less than January 2027 even though `12 > 1`, because the
/// comparison is year-major, not month-major.
extension MonthKey: Comparable {
    static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}
