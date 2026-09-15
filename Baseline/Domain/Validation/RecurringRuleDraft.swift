import Foundation

/// The user-editable fields of a recurring transaction rule, before it
/// becomes a persisted `RecurringRuleRecord`.
///
/// ## Amount is a magnitude, never signed
/// `amount` follows `Money`'s own sign convention -- the non-negative size
/// of every occurrence this rule posts -- with `kind` alone carrying
/// direction. See `TransactionDraft`'s doc comment for the fuller rationale,
/// which applies identically here.
///
/// ## Assumed shape
/// This is the exact shape `Baseline/Data/Mapping/RecurringRuleMapper.apply`
/// reads. Changing a field name here without updating it is a guaranteed
/// build failure. Unlike `TransactionDraft`, this shape carries no
/// `accountID`/`categoryID`: no service in `Baseline/Data/Services` yet
/// resolves those relationships from a `RecurringRuleDraft`, so adding them
/// speculatively would be an untested, unverified guess at a future
/// contract rather than a fix to today's.
struct RecurringRuleDraft: Equatable, Sendable {

    /// User-facing rule name, e.g. "Netflix" or "Paycheck". Validated
    /// non-empty (after trimming) and within `ValidationRules.maxNameLength`
    /// by `RecurringRuleDraftValidator`.
    var name: String

    /// The magnitude posted on every occurrence. Validated as strictly
    /// positive, for the same reason a transaction's amount is: a
    /// zero-amount occurrence records nothing.
    var amount: Money

    /// Whether every posted occurrence is money leaving or arriving the
    /// user's accounts.
    var kind: TransactionKind

    /// How often this rule repeats.
    var cadence: RecurrenceCadence

    /// The reference instant every occurrence is computed from.
    var anchorDate: Date

    /// The last date this rule is allowed to post an occurrence for, or
    /// `nil` to repeat indefinitely. `RecurringRuleDraftValidator` requires
    /// `endDate >= anchorDate` when present; equal is valid (a rule that
    /// posts exactly once).
    var endDate: Date?

    /// Whether occurrences post automatically when due, versus only ever
    /// being surfaced as a reminder to post manually.
    var autoPost: Bool

    /// Free-text memo carried onto every posted occurrence.
    var note: String

    init(
        name: String,
        amount: Money,
        kind: TransactionKind,
        cadence: RecurrenceCadence,
        anchorDate: Date,
        endDate: Date? = nil,
        autoPost: Bool = false,
        note: String = ""
    ) {
        self.name = name
        self.amount = amount
        self.kind = kind
        self.cadence = cadence
        self.anchorDate = anchorDate
        self.endDate = endDate
        self.autoPost = autoPost
        self.note = note
    }
}
