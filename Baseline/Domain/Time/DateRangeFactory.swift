import Foundation

/// Builds and shifts the `DateRange` a `DateRangeScope` (week/month/year)
/// resolves to for a given date and calendar.
///
/// This is a stateless, pure struct on purpose: given the same
/// `(scope, date, calendar)` triple it always produces the same
/// `DateRange`, with no dependency on ambient state (`Date()`,
/// `Calendar.current`, or otherwise). Every method takes its calendar
/// explicitly, so callers control time zone and `firstWeekday` rather than
/// this type guessing at a user's preference.
struct DateRangeFactory: Sendable {
    init() {}

    /// The half-open range for `scope` that contains `date`.
    ///
    /// Delegates to `Calendar.dateInterval(of:for:)`, Foundation's own,
    /// well-tested API for exactly this computation: it already accounts
    /// for months of differing length, leap years, and -- for `.week` --
    /// the calendar's `firstWeekday`, so this type does not hand-roll any
    /// of that boundary arithmetic itself.
    func range(for scope: DateRangeScope, containing date: Date, calendar: Calendar) -> DateRange {
        let component = calendarComponent(for: scope)
        guard let interval = calendar.dateInterval(of: component, for: date) else {
            // `dateInterval(of:for:)` only returns `nil` for a handful of
            // exotic, non-Gregorian calendar/component combinations that do
            // not apply to week/month/year on the Gregorian calendars this
            // app uses. Falling back to a zero-width range at `date` keeps
            // this method non-optional (a `DateRangeScope` always resolves
            // to *some* range in normal use) while making the failure mode
            // obviously wrong -- "contains nothing" -- rather than silently
            // plausible.
            return DateRange(start: date, end: date)
        }
        return DateRange(start: interval.start, end: interval.end)
    }

    /// Moves `range` forward or backward by `steps` whole units of `scope`
    /// (e.g. `steps: 1, scope: .month` moves one calendar month forward),
    /// recomputing the interval from the shifted start rather than adding a
    /// fixed number of seconds.
    ///
    /// ## Why recompute instead of adding seconds
    /// A fixed-duration shift (e.g. "add 30 * 86400 seconds") is wrong in
    /// two independent ways that both matter here: months are not a fixed
    /// number of seconds apart (28, 29, 30, and 31-day months all exist),
    /// and even a single day is not always 86,400 seconds long in a time
    /// zone that observes daylight saving time (a spring-forward day is 23
    /// hours; a fall-back day is 25). Adding a calendar unit to `start` via
    /// `calendar.date(byAdding:)` and then re-deriving the interval with
    /// `dateInterval(of:for:)` sidesteps both problems: the result is
    /// always "the next/previous whole week, month, or year", never an
    /// off-by-some-hours span.
    func shifted(_ range: DateRange, by steps: Int, scope: DateRangeScope, calendar: Calendar) -> DateRange {
        guard steps != 0 else { return range }
        let component = calendarComponent(for: scope)
        guard let shiftedStart = calendar.date(byAdding: component, value: steps, to: range.start) else {
            return range
        }
        return self.range(for: scope, containing: shiftedStart, calendar: calendar)
    }

    /// Maps a `DateRangeScope` to the `Calendar.Component` that both
    /// `dateInterval(of:for:)` and `date(byAdding:)` expect.
    private func calendarComponent(for scope: DateRangeScope) -> Calendar.Component {
        switch scope {
        case .week:
            return .weekOfYear
        case .month:
            return .month
        case .year:
            return .year
        }
    }
}
