import Foundation

/// Small, Foundation-only `Calendar` helpers shared by both production code
/// and tests.
///
/// This file lives under `Baseline/Support/Extensions/`, not
/// `Baseline/Domain/`, but it is kept Foundation-only regardless: every
/// caller of these helpers -- including everything in `Domain/Time` -- is
/// itself Foundation-only, so importing anything heavier here would defeat
/// the point of keeping the domain layer portable.
extension Calendar {
    /// A canonical, deterministic Gregorian calendar pinned to UTC.
    ///
    /// Production code that needs "a calendar" but has no user preference to
    /// respect yet (e.g. persisting a normalized day boundary) should use
    /// this rather than `Calendar.current`, because `Calendar.current`
    /// silently varies with the device's region/timezone settings and would
    /// make identical input produce different stored values on different
    /// devices. Real user-facing scoping (week/month/year ranges for
    /// display) should still be handed an explicit calendar reflecting the
    /// user's actual time zone and week-start preference -- this canonical
    /// calendar is the deterministic fallback for internal bookkeeping, not
    /// a replacement for that.
    static var baselineUTC: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// The start (local midnight) of the calendar day containing `date`.
    ///
    /// This is a thin, intention-revealing wrapper over Foundation's own
    /// `Calendar.startOfDay(for:)` -- it is not reimplemented here, since
    /// Foundation's version already handles every edge case (including the
    /// rare calendar day that is 23 or 25 hours long across a DST
    /// transition) correctly. The wrapper exists so every call site in this
    /// codebase spells day-normalization the same way and so the "why" is
    /// documented once, here, instead of re-explained at every call site.
    ///
    /// ## Why transaction dates normalize to day-start
    /// A user enters transactions throughout the day -- a coffee at 8am, a
    /// grocery run at 6pm -- and both must group together and compare equal
    /// as "the same day" for daily totals, duplicate detection, and
    /// calendar-grid display. If dates were stored and compared with their
    /// original time-of-day intact, two transactions on the same day but
    /// different times would never compare equal even though the UI treats
    /// them as the same day bucket. Normalizing to day-start removes the
    /// time-of-day as a source of that ambiguity at the one place it is
    /// computed, rather than forcing every call site to remember to do it.
    func normalizedDayStart(for date: Date) -> Date {
        startOfDay(for: date)
    }
}
