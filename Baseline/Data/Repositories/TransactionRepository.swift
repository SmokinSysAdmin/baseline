import Foundation

/// Read access to transactions, expressed only in domain value types.
///
/// ## Why a protocol rather than just the SwiftData type
/// Everything above this line — view models, and therefore the tests that
/// cover them — must be able to run with no persistence stack at all. A view
/// model that holds a `SwiftDataTransactionRepository` needs a `ModelContainer`
/// to exist before it can be constructed, which drags a schema, a migration
/// plan and a store file into a test that only wanted to check that a filter
/// narrows a list. A view model that holds `any TransactionRepository` can be
/// handed an array-backed fake in one line.
///
/// ## Why it returns snapshots and nothing else
/// No method here mentions `TransactionRecord`, `ModelContext` or
/// `FetchDescriptor`. That is the actual boundary: a `@Model` object handed
/// upward would carry lazy faulting, reference semantics and context affinity
/// into the view layer, and would not be `Sendable`. `TransactionSnapshot` is an
/// immutable value, so once it is returned nothing can change underneath the
/// caller.
///
/// ## Why `@MainActor`
/// The only real implementation reads a `ModelContext` — in this app, always
/// the container's `mainContext`, which is bound to the main actor. Marking the
/// *protocol* rather than only the implementation means the isolation is part of
/// the contract, so a fake cannot accidentally be written as something a caller
/// would have to `await`, and every call site is uniformly synchronous.
///
/// ## Why it is this small
/// Three methods, because three is what the features need: the full list, one
/// date window (every report, budget and cashflow view works in a window), and
/// one row by identity (the detail and edit screens). Anything narrower —
/// "transactions for this category in this month" — is a domain question
/// answered by `TransactionFilter` over the result of `inRange(_:)`, not a new
/// query. That is the same principle `RecordPredicates` documents: fetch a
/// slightly wider set and narrow it in Swift.
@MainActor
protocol TransactionRepository {

    /// Every transaction, newest first.
    func all() throws -> [TransactionSnapshot]

    /// Transactions whose date falls in the half-open interval
    /// `[range.start, range.end)`, newest first.
    ///
    /// Half-open matches `DateRange.contains(_:)` and
    /// `RecordPredicates.transactions(inRangeFrom:to:)`, so consecutive ranges
    /// tile without double-counting the boundary instant.
    func inRange(_ range: DateRange) throws -> [TransactionSnapshot]

    /// The transaction with this identity, or `nil` if it has been deleted.
    ///
    /// Returning `nil` rather than throwing is deliberate: a detail screen
    /// still holding an ID for a row the user just deleted is an ordinary race,
    /// not an error worth an alert.
    func byID(_ id: UUID) throws -> TransactionSnapshot?
}
