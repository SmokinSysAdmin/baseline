import Foundation

/// The single source of deterministic `Calendar` values for every test
/// target suite, plus a small `Date`-building helper.
///
/// ## Why centralize this
/// Domain code under test (`MonthKey`, `DateRange`, `DateRangeFactory`, and
/// anything built on top of them later) is explicitly forbidden from using
/// `Calendar.current` -- every function takes an explicit `calendar`
/// parameter. Tests need the mirror image of that discipline: one shared,
/// well-known set of calendars, rather than every test file constructing
/// its own slightly-different `Calendar(identifier: .gregorian)` and
/// risking silent divergence (e.g. one file forgetting to pin `timeZone`
/// and picking up whatever the CI runner's local zone happens to be).
enum TestCalendar {
    /// A Gregorian calendar pinned to UTC (`secondsFromGMT: 0`). This is the
    /// default calendar for tests that are not specifically exercising
    /// week-start or time-zone/DST behavior, because UTC never observes
    /// daylight saving time and so never introduces the 23/25-hour-day
    /// surprises that a local-time-zone calendar would.
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// `utc`, but with weeks starting on Sunday. `Calendar.firstWeekday`
    /// uses `1 == Sunday ... 7 == Saturday`, matching `DateComponents`'
    /// `.weekday` numbering.
    static var utcSundayFirst: Calendar {
        var calendar = utc
        calendar.firstWeekday = 1
        return calendar
    }

    /// `utc`, but with weeks starting on Monday (`firstWeekday == 2`).
    /// Kept alongside `utcSundayFirst` specifically so factory tests can
    /// assert the two produce *different* week ranges for the same input
    /// date -- the app's week-start preference is not yet fixed, so both
    /// behaviors must be pinned by tests independently of which one ships
    /// as the default.
    static var utcMondayFirst: Calendar {
        var calendar = utc
        calendar.firstWeekday = 2
        return calendar
    }

    /// A Gregorian calendar in `America/Chicago`, the US Central time zone
    /// that observes daylight saving time. Used specifically by tests that
    /// must prove date-range arithmetic is done via calendar unit addition
    /// (which stays anchored to local midnight across a DST transition)
    /// rather than fixed-duration second offsets (which would drift by an
    /// hour across that same transition).
    static var chicago: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    /// Builds a `Date` from explicit calendar components, defaulting to
    /// midnight and to the `utc` calendar. Centralizing this avoids every
    /// test file repeating the same `DateComponents` boilerplate and, more
    /// importantly, avoids every test file force-unwrapping
    /// `calendar.date(from:)` inline with no explanation of why that
    /// force-unwrap is safe.
    ///
    /// The force-unwrap here *is* safe: every call site passes a literal,
    /// valid Gregorian calendar date (this helper is not exposed to
    /// untrusted input), so a `nil` result would mean a test itself is
    /// broken -- which should fail loudly and immediately, not be papered
    /// over with `XCTUnwrap` machinery that adds no safety a hand-checked
    /// literal date doesn't already have.
    static func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0,
        calendar: Calendar = TestCalendar.utc
    ) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return calendar.date(from: components)!
    }
}
