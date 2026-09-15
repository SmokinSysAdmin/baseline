import Foundation
import SwiftData

/// Every `#Predicate` in the app. This is the only file in the project that
/// is allowed to contain one.
///
/// ## Why centralize
/// `#Predicate` is a macro that compiles a Swift closure into a query
/// expression evaluated by the persistence engine, not by Swift. Expressions
/// the compiler accepts happily can therefore fail at *runtime* — commonly
/// as a trap reading "Unexpected type for Expansion", and in some reported
/// cases only on device while working fine in the Simulator. That makes
/// predicates the single highest-risk construct in this codebase, so all of
/// them live here where the entire risky surface can be read in one sitting
/// and reviewed as a unit.
///
/// ## The two rules
///
/// **1. Hoist every value into a local constant before the macro closure.**
/// Not a style preference. The macro captures whatever appears inside the
/// closure body and must turn it into a query expression; a property access,
/// a method call, an optional unwrap, or a computed enum bridge performed
/// *inside* the closure is a Swift expression the query engine has no
/// equivalent for. Assigning the value to a plain `let` first means the
/// closure only ever references a simple captured constant of a supported
/// type. Every function below does this even when the parameter is already a
/// bare value, so the pattern is impossible to drift away from by copying a
/// neighbouring function.
///
/// **2. The permitted vocabulary is deliberately tiny.** Only:
/// * `==` on `String`, `Bool` and `UUID`
/// * `>=` and `<` on `Date`
/// * `&&` joining the above
///
/// Everything else is banned here and must be done in Swift after the fetch,
/// on `Baseline/Domain` snapshot types:
/// * **No enum comparison.** Predicate on the `…Raw` `String` property, never
///   on the computed enum bridge (`kind`, `cadence`) — that bridge does not
///   exist as far as the store is concerned.
/// * **No relationship traversal** (`$0.account?.name == …`). It compiles and
///   is a well-known source of runtime failures; fetch and filter in Swift.
/// * **No optional chaining or `!= nil` on relationships.**
/// * **No `contains` on collections**, and no `IN`-style membership.
/// * **No string methods** — `localizedStandardContains`,
///   `localizedUppercase`, `lowercased()` and friends compile and then crash.
///   Search is done in Swift over fetched snapshots.
/// * **No `<=` or `>` on `Date`.** Ranges are always half-open
///   (`>= lower && < upper`), which is also the only formulation that handles
///   a month boundary correctly without worrying about sub-second precision.
///
/// If a new screen seems to need something outside this vocabulary, the
/// answer is almost always to fetch a slightly wider set with a predicate
/// that obeys these rules and narrow it in Swift — not to add a cleverer
/// predicate. A predicate that crashes on a user's device is unrecoverable
/// from the app's side; an over-broad fetch is a performance note.
enum RecordPredicates {

    // MARK: - TransactionRecord

    /// Transactions whose `date` falls in the half-open interval
    /// `[start, end)`.
    ///
    /// Half-open by design: passing consecutive month starts yields exactly
    /// one month with no risk of double-counting the boundary instant, which
    /// is what every monthly report and budget-progress query needs.
    static func transactions(inRangeFrom start: Date, to end: Date) -> Predicate<TransactionRecord> {
        let lower = start
        let upper = end
        return #Predicate<TransactionRecord> { $0.date >= lower && $0.date < upper }
    }

    /// Transactions of a single direction.
    ///
    /// Note what this does *not* do: it never mentions
    /// `TransactionRecord.kind`. The enum is unwrapped to its raw `String`
    /// here, in Swift, before the macro sees anything.
    static func transactions(kind: TransactionKind) -> Predicate<TransactionRecord> {
        let raw = kind.rawValue
        return #Predicate<TransactionRecord> { $0.kindRaw == raw }
    }

    /// Transactions of one direction within a half-open date range — the
    /// combination every cashflow summary needs, expressed once so no call
    /// site has to compose two predicates.
    static func transactions(
        kind: TransactionKind,
        inRangeFrom start: Date,
        to end: Date
    ) -> Predicate<TransactionRecord> {
        let raw = kind.rawValue
        let lower = start
        let upper = end
        return #Predicate<TransactionRecord> {
            $0.kindRaw == raw && $0.date >= lower && $0.date < upper
        }
    }

    /// The transaction already posted for a given recurrence occurrence, if
    /// any.
    ///
    /// This is the idempotency check for recurring posting: the posting
    /// service fetches with this predicate immediately before inserting and
    /// skips the insert when anything comes back. See
    /// `TransactionRecord.occurrenceKey` for the key format and for why
    /// `@Attribute(.unique)` was deliberately not used to get the same
    /// guarantee for free (it would upsert-collide every manual transaction,
    /// all of which share the `""` default).
    ///
    /// Callers must never pass `""`: that matches every manual transaction in
    /// the store.
    static func transaction(occurrenceKey key: String) -> Predicate<TransactionRecord> {
        let target = key
        return #Predicate<TransactionRecord> { $0.occurrenceKey == target }
    }

    /// The single transaction with this identity.
    static func transaction(id: UUID) -> Predicate<TransactionRecord> {
        let target = id
        return #Predicate<TransactionRecord> { $0.id == target }
    }

    // MARK: - AccountRecord

    /// Accounts the user has not archived — the set offered in pickers.
    ///
    /// Spelled `== false` rather than `!$0.isArchived`: boolean negation is
    /// outside this file's permitted vocabulary, and an explicit comparison
    /// translates to a query expression with no ambiguity.
    static func unarchivedAccounts() -> Predicate<AccountRecord> {
        #Predicate<AccountRecord> { $0.isArchived == false }
    }

    /// The single account with this identity.
    static func account(id: UUID) -> Predicate<AccountRecord> {
        let target = id
        return #Predicate<AccountRecord> { $0.id == target }
    }

    // MARK: - CategoryRecord

    /// Categories the user has not archived — the set offered in pickers.
    static func unarchivedCategories() -> Predicate<CategoryRecord> {
        #Predicate<CategoryRecord> { $0.isArchived == false }
    }

    /// Unarchived categories restricted to one `CategoryKind`.
    ///
    /// Filters on `kindRaw`, never on the computed `kind`. Note that this
    /// matches the stored kind *exactly*: it will not return `.both`
    /// categories when asked for `.expense`. "Which categories may tag an
    /// expense" is `CategoryKind.allows(_:)`, a domain question answered in
    /// Swift after fetching with `unarchivedCategories()` — precisely the
    /// kind of logic that must not migrate into a predicate.
    static func unarchivedCategories(kind: CategoryKind) -> Predicate<CategoryRecord> {
        let raw = kind.rawValue
        return #Predicate<CategoryRecord> { $0.isArchived == false && $0.kindRaw == raw }
    }

    /// The single category with this identity.
    static func category(id: UUID) -> Predicate<CategoryRecord> {
        let target = id
        return #Predicate<CategoryRecord> { $0.id == target }
    }

    // MARK: - BudgetRecord

    /// Budgets the user has not archived.
    ///
    /// Deliberately *not* "budgets that apply to the current month": that
    /// question depends on `repeatsMonthly` plus a start/end month
    /// comparison, which is `BudgetSnapshot.isActive(in:)`'s job in the
    /// domain layer. Encoding it here would mean re-deriving month
    /// arithmetic inside a query expression.
    static func activeBudgets() -> Predicate<BudgetRecord> {
        #Predicate<BudgetRecord> { $0.isActive == true }
    }

    /// The single budget with this identity.
    static func budget(id: UUID) -> Predicate<BudgetRecord> {
        let target = id
        return #Predicate<BudgetRecord> { $0.id == target }
    }

    // MARK: - RecurringRuleRecord

    /// Recurring rules the user has not paused.
    static func activeRecurringRules() -> Predicate<RecurringRuleRecord> {
        #Predicate<RecurringRuleRecord> { $0.isActive == true }
    }

    /// Active recurring rules whose cached `nextDueDate` falls strictly
    /// before `cutoff` — the candidate set for a catch-up posting pass.
    ///
    /// `nextDueDate` is a denormalized cache (see
    /// `RecurringRuleRecord.nextDueDate`) and is only ever used to *narrow*
    /// the fetch. Whether an occurrence is genuinely due, and which indices
    /// are owed, is always recomputed by `RecurrenceScheduler` from the
    /// anchor date and cadence, so a stale cache can cost an unnecessary
    /// fetch but can never post a wrong transaction.
    static func recurringRulesDue(before cutoff: Date) -> Predicate<RecurringRuleRecord> {
        let upper = cutoff
        return #Predicate<RecurringRuleRecord> { $0.isActive == true && $0.nextDueDate < upper }
    }

    /// The single recurring rule with this identity.
    static func recurringRule(id: UUID) -> Predicate<RecurringRuleRecord> {
        let target = id
        return #Predicate<RecurringRuleRecord> { $0.id == target }
    }
}
