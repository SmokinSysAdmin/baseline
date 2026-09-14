import Foundation

/// An immutable, denormalized snapshot of a recurring transaction rule (a
/// subscription, paycheck, or bill), decoupled from SwiftData so
/// `RecurrenceScheduler` and view models can construct and compare rule data
/// without touching the persistence stack. See `TransactionSnapshot`'s doc
/// comment for the full rationale behind the snapshot pattern used
/// throughout this directory.
///
/// ## `occurrenceIndex` is a cursor, not a count
/// `occurrenceIndex` names the index of the **next** occurrence still owed a
/// posted transaction -- everything strictly before it has already been
/// posted. `RecurrenceScheduler.dueOccurrences` starts scanning from exactly
/// this index, so advancing it (by however many occurrences a caller
/// actually posts) is the only bookkeeping needed to make posting
/// idempotent: re-running the same scan before the cursor advances would
/// always re-derive the same due dates, never skip or duplicate one.
struct RecurringRuleSnapshot: Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity, shared with the persisted model this snapshot was
    /// mapped from.
    let id: UUID

    /// User-facing rule name, e.g. "Netflix" or "Paycheck".
    let name: String

    /// The magnitude posted on every occurrence. Defensively re-derived via
    /// `.magnitude` in the initializer; see `Money`'s and
    /// `TransactionSnapshot`'s sign-convention doc comments.
    let amount: Money

    /// Whether every posted occurrence is money leaving or arriving the
    /// user's accounts.
    let kind: TransactionKind

    /// How often this rule repeats.
    let cadence: RecurrenceCadence

    /// The reference instant every occurrence is computed from. Occurrence
    /// `0` is this exact date; see `RecurrenceScheduler`'s doc comment for
    /// why every later occurrence is computed from this anchor directly,
    /// never from the previous occurrence.
    let anchorDate: Date

    /// The index of the next occurrence still owed a posted transaction; see
    /// this type's doc comment above.
    let occurrenceIndex: Int

    /// The last date this rule is allowed to post an occurrence for, or
    /// `nil` if it repeats indefinitely.
    let endDate: Date?

    /// `true` while the user has not paused/deleted this rule. An inactive
    /// rule never produces due occurrences, regardless of its cadence or
    /// date range.
    let isActive: Bool

    /// Whether occurrences post automatically when due, versus only ever
    /// being surfaced to the user as a reminder to post manually.
    let autoPost: Bool

    /// Free-text memo carried onto every posted occurrence, empty by
    /// default.
    let note: String

    /// The account every occurrence posts against, or `nil` if unset.
    let accountID: UUID?

    /// The category every occurrence is tagged with, or `nil` if
    /// uncategorized.
    let categoryID: UUID?

    init(
        id: UUID = UUID(),
        name: String,
        amount: Money,
        kind: TransactionKind,
        cadence: RecurrenceCadence,
        anchorDate: Date,
        occurrenceIndex: Int = 0,
        endDate: Date? = nil,
        isActive: Bool = true,
        autoPost: Bool = false,
        note: String = "",
        accountID: UUID? = nil,
        categoryID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount.magnitude
        self.kind = kind
        self.cadence = cadence
        self.anchorDate = anchorDate
        self.occurrenceIndex = occurrenceIndex
        self.endDate = endDate
        self.isActive = isActive
        self.autoPost = autoPost
        self.note = note
        self.accountID = accountID
        self.categoryID = categoryID
    }
}
