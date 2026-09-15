import Foundation
import SwiftData

/// The persisted form of a recurring transaction rule (a subscription, a
/// bill, a paycheck).
///
/// See `AccountRecord`'s doc comment for the dumb-record policy every model
/// in this directory follows.
///
/// ## `occurrenceIndex` is a cursor, not a count
/// It names the index of the **next** occurrence still owed a posted
/// transaction: everything strictly before it has already been posted.
/// `RecurrenceScheduler` scans forward from exactly this index, so advancing
/// it by however many occurrences were actually posted is the only
/// bookkeeping needed. Combined with `TransactionRecord.occurrenceKey`
/// (`"<ruleUUID>#<index>"`, checked by an explicit pre-insert fetch), posting
/// is idempotent even if a catch-up pass runs twice.
///
/// ## Why there is no `transactions` relationship
/// Posted transactions reference their origin rule through
/// `TransactionRecord.originRuleID`, a plain `UUID?`. Deleting a rule
/// therefore cannot touch, nullify, or cascade into ledger entries the user
/// has already reconciled — the strongest possible guarantee, obtained by
/// simply not modelling the edge.
@Model
final class RecurringRuleRecord {
    /// Stable identity, generated on creation and shared with
    /// `RecurringRuleSnapshot.id` once mapped.
    var id: UUID = UUID()

    /// User-facing rule name, e.g. "Netflix" or "Paycheck".
    var name: String = ""

    /// The magnitude posted on every occurrence, in minor currency units,
    /// always non-negative. Direction lives in `kindRaw`.
    var amountMinorUnits: Int = 0

    /// `TransactionKind.rawValue` — whether occurrences are expenses or
    /// income. Read and write it through `kind`; predicate on the raw value.
    var kindRaw: String = TransactionKind.expense.rawValue

    /// `RecurrenceCadence.rawValue` — how often the rule repeats. Read and
    /// write it through `cadence`; predicate on the raw value.
    var cadenceRaw: String = RecurrenceCadence.monthly.rawValue

    /// The reference instant every occurrence is computed from. Occurrence
    /// `0` is this exact date, and every later occurrence is derived from
    /// this anchor directly rather than from the previous occurrence, so
    /// month-end and DST drift cannot accumulate.
    var anchorDate: Date = Date()

    /// The index of the next occurrence still owed a posted transaction; see
    /// this type's doc comment.
    var occurrenceIndex: Int = 0

    /// The due date of the occurrence at `occurrenceIndex`.
    ///
    /// A denormalized cache, maintained by the posting service alongside
    /// `occurrenceIndex`. It exists purely so a SwiftUI `@Query(sort:)` can
    /// order "upcoming" rules by when they next fire without pulling
    /// recurrence math into the persistence or view layer — `#Predicate` and
    /// `SortDescriptor` cannot call domain code. It is never the source of
    /// truth: the authority is always
    /// `RecurrenceScheduler`'s computation from `anchorDate`, `cadenceRaw`
    /// and `occurrenceIndex`, so a stale value degrades sort order and
    /// nothing else.
    var nextDueDate: Date = Date()

    /// The last date this rule may post an occurrence for, or `nil` if it
    /// repeats indefinitely.
    var endDate: Date? = nil

    /// `true` while the user has not paused this rule. An inactive rule
    /// produces no due occurrences regardless of cadence or date range.
    var isActive: Bool = true

    /// Whether occurrences post automatically when due, versus only being
    /// surfaced as a reminder for the user to post manually.
    var autoPost: Bool = false

    /// Free-text memo copied onto every posted occurrence.
    var note: String = ""

    /// Creation timestamp.
    var createdAt: Date = Date()

    /// The account every occurrence posts against, or `nil` if unset or the
    /// account was hard-deleted (`.nullify`).
    ///
    /// Child side of the relationship: no annotation and no `inverse:` —
    /// `AccountRecord.recurringRules` owns the declaration. Declaring
    /// `inverse:` on both sides is a compile error.
    var account: AccountRecord? = nil

    /// The category every occurrence is tagged with, or `nil` if
    /// uncategorized or the category was hard-deleted (`.nullify`). Child
    /// side; unannotated by design.
    var category: CategoryRecord? = nil

    /// Creates a recurring rule row.
    ///
    /// Relationships are deliberately not initializer parameters; the
    /// repository layer inserts the rule into a `ModelContext` first and
    /// assigns `account`/`category` afterwards. See `AccountRecord.init`.
    init(
        id: UUID = UUID(),
        name: String = "",
        amountMinorUnits: Int = 0,
        kindRaw: String = TransactionKind.expense.rawValue,
        cadenceRaw: String = RecurrenceCadence.monthly.rawValue,
        anchorDate: Date = Date(),
        occurrenceIndex: Int = 0,
        nextDueDate: Date = Date(),
        endDate: Date? = nil,
        isActive: Bool = true,
        autoPost: Bool = false,
        note: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.amountMinorUnits = amountMinorUnits
        self.kindRaw = kindRaw
        self.cadenceRaw = cadenceRaw
        self.anchorDate = anchorDate
        self.occurrenceIndex = occurrenceIndex
        self.nextDueDate = nextDueDate
        self.endDate = endDate
        self.isActive = isActive
        self.autoPost = autoPost
        self.note = note
        self.createdAt = createdAt
    }

    /// `kindRaw` bridged to its enum. Computed, not persisted: never
    /// reference it from a `#Predicate` or `SortDescriptor`.
    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// `cadenceRaw` bridged to its enum. Computed, not persisted. An
    /// unrecognized raw value falls back to `.monthly` rather than trapping,
    /// so one bad row cannot crash the recurring list.
    var cadence: RecurrenceCadence {
        get { RecurrenceCadence(rawValue: cadenceRaw) ?? .monthly }
        set { cadenceRaw = newValue.rawValue }
    }
}
