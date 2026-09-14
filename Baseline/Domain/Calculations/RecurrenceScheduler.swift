import Foundation

/// Computes the due dates a `RecurringRuleSnapshot` produces.
///
/// ## The single most important invariant in this file: anchor, never drift
/// Every occurrence is computed **directly from the rule's `anchorDate`**,
/// by adding `index` whole cadence units to it in one step --
/// `calendar.date(byAdding: unit, value: index * multiplier, to: anchor)` --
/// never by repeatedly stepping forward from the previous occurrence.
///
/// The difference matters most for a monthly rule anchored on a day that
/// does not exist in every month, e.g. the 31st. Iterating forward drifts
/// and permanently loses that anchor:
///
///   Jan 31 -> (+1 month, clamped) -> Feb 28 -> (+1 month FROM Feb 28) -> **Mar 28**
///
/// which is wrong: the 31st never comes back, because each step's clamped
/// result becomes the next step's input. Computing every occurrence fresh
/// from the anchor instead gives:
///
///   index 0: Jan 31 -> Jan 31
///   index 1: Jan 31 + 1 month -> Feb 28 (clamped, February has no 31st)
///   index 2: Jan 31 + 2 months -> **Mar 31** (correct -- clamping is
///            recomputed against the *original* day-of-month 31, not
///            against February's already-clamped 28)
///
/// `RecurrenceMonthEndTests` is the regression suite for exactly this
/// property; do not "simplify" this type into a loop that steps from the
/// last computed date, even though that refactor looks harmless in isolation.
///
/// ## Calendar arithmetic only, never fixed-second offsets
/// Days are added via `.day` on the injected `Calendar`, never via
/// `addingTimeInterval(86400)` or any other fixed-duration arithmetic.
/// A calendar day is not always 86,400 seconds long in a time zone that
/// observes daylight saving time (23 hours on the spring-forward day, 25 on
/// the fall-back day); only calendar-unit addition stays anchored to the
/// same local wall-clock time across that transition. See
/// `RecurrenceMonthEndTests`'s biweekly/DST test for the regression case.
///
/// ## Time is always injected
/// No method here calls `Date()` or reads `Calendar.current`; every method
/// takes an explicit `calendar: Calendar`, and every reference instant
/// (`anchor`, `asOf`) is a caller-supplied `Date`. This keeps every
/// computation deterministic and keeps this type free of the untestable
/// "what time is it right now" ambiguity `DateProviding` exists to remove
/// elsewhere in the domain layer.
struct RecurrenceScheduler: Sendable {
    init() {}

    /// The date of occurrence `index`, counting from `anchor` (occurrence
    /// `0` is `anchor` itself).
    ///
    /// ## Negative `index`
    /// This deliberately computes a real, well-defined **past** date rather
    /// than returning `nil`: `calendar.date(byAdding:value:to:)` is just as
    /// well-defined for a negative value as a positive one, and there is no
    /// principled reason for this function to special-case the sign of
    /// `index` when the underlying arithmetic does not need it to. `nil` is
    /// reserved for the (practically unreachable, for a Gregorian calendar
    /// within any realistic year range) case where `Calendar` itself cannot
    /// represent the result -- not for "the caller asked for something
    /// before the anchor". Nothing in `dueOccurrences` ever calls this with
    /// a negative index (`rule.occurrenceIndex` only ever advances forward
    /// from `0`), so this only matters to a caller working with occurrence
    /// arithmetic directly.
    func date(
        forOccurrenceIndex index: Int,
        anchor: Date,
        cadence: RecurrenceCadence,
        calendar: Calendar
    ) -> Date? {
        let (component, multiplier) = unit(for: cadence)
        return calendar.date(byAdding: component, value: index * multiplier, to: anchor)
    }

    /// Every occurrence of `rule` that is due on or before `asOf`, starting
    /// from `rule.occurrenceIndex` (occurrences before that index are
    /// treated as already posted and are never re-emitted), in ascending
    /// date order.
    ///
    /// - Inactive rules (`!rule.isActive`) always return `[]`.
    /// - The `asOf` boundary is **inclusive**: an occurrence due at exactly
    ///   `asOf` is included, because a bill due today must be postable
    ///   today, not tomorrow.
    /// - Scanning stops at `rule.endDate` if set: an occurrence strictly
    ///   after `endDate` is never included, even if it would otherwise be
    ///   `<= asOf`.
    /// - `limit` caps how many occurrences are ever returned, most
    ///   recent-anchor-first is not a thing here -- the returned occurrences
    ///   are always the **earliest** outstanding ones, so a rule anchored
    ///   years in the past cannot make a caller backfill an unbounded
    ///   number of occurrences on a single call (e.g. at app launch).
    func dueOccurrences(
        rule: RecurringRuleSnapshot,
        asOf: Date,
        calendar: Calendar,
        limit: Int
    ) -> [RecurrenceOccurrence] {
        guard rule.isActive, limit > 0 else { return [] }

        var results: [RecurrenceOccurrence] = []
        var index = rule.occurrenceIndex
        while results.count < limit {
            guard let occurrenceDate = date(
                forOccurrenceIndex: index,
                anchor: rule.anchorDate,
                cadence: rule.cadence,
                calendar: calendar
            ) else {
                break
            }
            if let endDate = rule.endDate, occurrenceDate > endDate {
                break
            }
            guard occurrenceDate <= asOf else { break }
            results.append(RecurrenceOccurrence(ruleID: rule.id, index: index, date: occurrenceDate))
            index += 1
        }
        return results
    }

    /// The date of `rule`'s next outstanding occurrence (the one at
    /// `rule.occurrenceIndex`), or `nil` if the rule is inactive or that
    /// occurrence would fall after `rule.endDate`.
    func nextDueDate(rule: RecurringRuleSnapshot, calendar: Calendar) -> Date? {
        guard rule.isActive else { return nil }
        guard let occurrenceDate = date(
            forOccurrenceIndex: rule.occurrenceIndex,
            anchor: rule.anchorDate,
            cadence: rule.cadence,
            calendar: calendar
        ) else {
            return nil
        }
        if let endDate = rule.endDate, occurrenceDate > endDate {
            return nil
        }
        return occurrenceDate
    }

    /// Maps a cadence to the `Calendar.Component` to add and the multiplier
    /// applied to `index` before adding it -- e.g. biweekly is "14 days per
    /// occurrence", expressed as `.day` with multiplier `14` rather than as
    /// a nonexistent "every two weeks" calendar component.
    private func unit(for cadence: RecurrenceCadence) -> (component: Calendar.Component, multiplier: Int) {
        switch cadence {
        case .weekly:
            return (.day, 7)
        case .biweekly:
            return (.day, 14)
        case .monthly:
            return (.month, 1)
        case .yearly:
            return (.year, 1)
        }
    }
}
