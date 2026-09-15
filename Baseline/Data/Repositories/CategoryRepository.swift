import Foundation

/// Read access to categories, expressed only in domain value types.
///
/// See `TransactionRepository` for why this layer exists, why it returns
/// snapshots, and why it is `@MainActor`.
///
/// ## Why there is no `unarchived(kind:)` here
/// `RecordPredicates` does offer `unarchivedCategories(kind:)`, and it is
/// tempting to expose it. It is not exposed, because it answers a subtly *wrong*
/// question: it matches the stored kind exactly, so asking for `.expense` omits
/// every `.both` category. The question a screen actually has is "which
/// categories may tag an expense", and the answer is
/// `CategoryKind.allows(_:)` applied in Swift to the result of `unarchived()` —
/// a domain rule, kept in the domain. Shipping a repository method whose name
/// suggests the right answer and whose behaviour gives a narrower one is how a
/// user ends up unable to pick "Gifts & Refunds" for a refund.
///
/// ## Why `all()` includes archived categories
/// Same reason as accounts: an archived category is hidden from pickers but its
/// past transactions keep their label, so any historical breakdown needs the
/// full set to resolve names.
///
/// ## Why the system category is not surfaced separately
/// Exactly one seeded category has `isSystem == true`, and screens that need to
/// treat it differently — the delete sheet, which must not offer it as a target
/// for deletion — find it by checking `CategorySnapshot.isSystem` on the result
/// of `all()`. There is no `systemCategory()` method because there is no
/// predicate for `isSystem`, and per project rule this layer adds none: the
/// answer to a query `RecordPredicates` does not cover is always to fetch wider
/// and filter in Swift. With a category count in the low dozens that costs
/// nothing measurable, and it keeps the riskiest construct in the codebase
/// confined to one reviewed file.
@MainActor
protocol CategoryRepository {

    /// Every category, archived ones included, in the user's sort order.
    func all() throws -> [CategorySnapshot]

    /// Categories the user has not archived, in the user's sort order — the set
    /// offered in pickers. Filter by `CategoryKind.allows(_:)` at the call site.
    func unarchived() throws -> [CategorySnapshot]

    /// The category with this identity, or `nil` if it has been deleted.
    func byID(_ id: UUID) throws -> CategorySnapshot?
}
