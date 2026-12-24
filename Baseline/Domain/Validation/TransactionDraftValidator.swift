import Foundation

/// Validates a `TransactionDraft` before it is persisted.
///
/// ## Two overloads, one contract
/// `Baseline/Data/Services/TransactionService` validates a draft *before*
/// resolving its `accountID`/`categoryID` into records, so it has no
/// `CategorySnapshot` and, per the house rule against reading the clock
/// inside a validator, is never handed a `Date()` to check the draft's date
/// against. `validate(_:)` is exactly what it needs: every rule that needs
/// no context beyond the draft itself.
///
/// `validate(_:category:now:calendar:)` is the *complete* validation, adding
/// the category-kind match and the date-window check. A caller that already
/// has a resolved category and an injected clock -- an editor screen
/// checking a draft live as the user types, for instance -- should prefer
/// this overload; `validate(_:)` alone will pass a draft that this one would
/// reject.
///
/// ## Every problem is reported, not just the first
/// Both overloads return every failing rule, not just the first one found,
/// so a form can highlight every bad field in one pass instead of forcing
/// the user through a fix-one-resubmit-see-the-next cycle.
struct TransactionDraftValidator {

    init() {}

    /// Validates everything that does not require a resolved category or a
    /// clock. See the type's doc comment for exactly what this omits.
    func validate(_ draft: TransactionDraft) -> [ValidationError] {
        contextFreeErrors(for: draft)
    }

    /// The complete validation: everything `validate(_:)` checks, plus the
    /// category-kind match (only when `category` is non-`nil`) and the date
    /// window `[now - maxPastYears, now + maxFutureDays]`, both bounds
    /// inclusive.
    ///
    /// `now` and `calendar` are parameters, never read from the environment
    /// -- this type never calls `Date()` or uses `Calendar.current`, so a
    /// test can pin every boundary to an exact, hand-computed instant.
    func validate(
        _ draft: TransactionDraft,
        category: CategorySnapshot?,
        now: Date,
        calendar: Calendar
    ) -> [ValidationError] {
        var errors = contextFreeErrors(for: draft)

        if let category, !category.kind.allows(draft.kind) {
            errors.append(.categoryKindMismatch)
        }

        if let bounds = dateBounds(now: now, calendar: calendar) {
            if draft.date < bounds.earliest {
                errors.append(.dateTooFarInPast)
            } else if draft.date > bounds.latest {
                errors.append(.dateTooFarInFuture)
            }
        }

        return errors
    }

    // MARK: - Private

    /// The rules both overloads share: amount bounds and the two required
    /// relationships.
    private func contextFreeErrors(for draft: TransactionDraft) -> [ValidationError] {
        var errors: [ValidationError] = []

        if draft.amount.minorUnits <= 0 {
            errors.append(.nonPositiveAmount)
        } else if draft.amount.minorUnits > ValidationRules.maxAmountMinorUnits {
            errors.append(.amountTooLarge)
        }

        if draft.accountID == nil {
            errors.append(.missingAccount)
        }

        if draft.kind.isTransfer {
            // The server refuses a transfer with a category.
            if draft.categoryID != nil {
                errors.append(.categoryKindMismatch)
            }
        } else if draft.categoryID == nil {
            errors.append(.missingCategory)
        }

        return errors
    }

    /// The inclusive `[now - maxPastYears, now + maxFutureDays]` window a
    /// transaction's date must fall within. Returns `nil` only if `calendar`
    /// cannot represent one of the boundary dates, which is not expected for
    /// the Gregorian calendar within any realistic year range; a validator
    /// that cannot compute its own bounds skips the date check entirely
    /// rather than guessing.
    private func dateBounds(now: Date, calendar: Calendar) -> (earliest: Date, latest: Date)? {
        guard
            let earliest = calendar.date(byAdding: .year, value: -ValidationRules.maxPastYears, to: now),
            let latest = calendar.date(byAdding: .day, value: ValidationRules.maxFutureDays, to: now)
        else {
            return nil
        }
        return (earliest, latest)
    }
}
