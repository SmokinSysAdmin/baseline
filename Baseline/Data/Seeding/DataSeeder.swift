import Foundation
import SwiftData

/// Populates an empty store with the first-run accounts and categories.
///
/// ## Idempotent on two independent conditions
/// `seedIfNeeded` returns early if **either** a `seedVersion` in `UserDefaults`
/// says this version has already run, **or** a fetch finds any category already
/// in the store. Both guards, not one, because each covers a failure the other
/// cannot:
///
/// * **The `UserDefaults` stamp alone is not enough.** It lives outside the store,
///   so the two can disagree. A user who deletes and reinstalls gets a fresh
///   store — but on a device restored from a backup, or after the app's container
///   is restored while defaults are not, the stamp can be present with an empty
///   store, and the user would launch into an app with no categories at all.
///   It can also be the other way round: a store restored with data while the
///   stamp is missing would be seeded a second time, giving the user two of every
///   category.
/// * **The existence fetch alone is not enough either.** It is not free — it is a
///   store round-trip on the launch path — and it cannot distinguish "seeded" from
///   "the user created a category and deleted everything else". The stamp answers
///   the question without touching the store on every launch, which is the common
///   case, and versioning it leaves room for a future seed that adds rows to an
///   already-seeded store.
///
/// And both matter because **this code will be called more than once.** SwiftUI
/// may initialize an `App` struct or a view more than once, a scene can be
/// recreated, an iPad can show two windows of the same app, and Xcode Previews run
/// the very same code path repeatedly against a throwaway container. A single
/// guard makes duplicate seeding a matter of luck.
///
/// ## Call it from a root `.task` — never from an `init`
/// The one correct call site is a root view's `.task { }` (or an equivalent
/// one-shot lifecycle hook), and never `App.init`, never a view `init`, and never a
/// `body`. A view's `init` and `body` run an unpredictable number of times for
/// reasons the author does not control; `App.init` runs before the scene exists and
/// before any of this can be reported to the user, so a failure there can only
/// crash or be swallowed. From a `.task` the seeding happens once per appearance,
/// after the container is resolved, at a point where a thrown `ServiceError` can be
/// shown.
@MainActor
struct DataSeeder {

    /// The `UserDefaults` key holding the highest seed version that has run.
    ///
    /// Reverse-DNS-ish and explicit, because `UserDefaults.standard` is a shared
    /// namespace and a bare `"seedVersion"` is exactly the sort of key that
    /// collides with a dependency.
    static let seedVersionKey = "baseline.data.seedVersion"

    /// The seed version this build ships.
    ///
    /// An `Int` rather than a `Bool` so a future build that needs to add rows to
    /// an already-seeded store can bump this and branch on the stored value,
    /// instead of shipping a migration that has no way to tell what a given store
    /// has already seen.
    static let currentSeedVersion = 1

    private let defaults: UserDefaults

    /// - Parameter defaults: Injected so a test can hand in a scratch
    ///   `UserDefaults(suiteName:)` and assert both guards independently, rather
    ///   than mutating the shared standard defaults and leaking state between
    ///   tests.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Seeds the store if it has never been seeded, and does nothing otherwise.
    ///
    /// - Parameters:
    ///   - context: The container's `mainContext`.
    ///   - now: Stamped onto every seeded record's `createdAt`. Injected with a
    ///     `Date()` default so a test can pin the timestamps; this is the one
    ///     place in the type that reads a clock.
    func seedIfNeeded(context: ModelContext, now: Date = Date()) throws {
        guard !hasSeededAccordingToDefaults else { return }

        if try storeHasCategories(context) {
            // The store is already populated even though the stamp was missing —
            // a restored container, or a defaults domain that was reset. Record
            // the stamp so the next launch skips the fetch, and seed nothing:
            // adding a second set of categories to a store the user has been
            // using would be far worse than a redundant fetch.
            markSeeded()
            return
        }

        try seed(context: context, now: now)
        markSeeded()
    }

    // MARK: - Private

    private var hasSeededAccordingToDefaults: Bool {
        defaults.integer(forKey: Self.seedVersionKey) >= Self.currentSeedVersion
    }

    /// Whether any category exists.
    ///
    /// Categories rather than accounts or transactions: the catalogue guarantees a
    /// seeded store has categories, a user cannot end up with zero of them by
    /// ordinary use (`CategoryService.delete` always leaves the system row, which
    /// it refuses to delete), and `fetchLimit = 1` makes this a single-row lookup
    /// rather than a count over the table.
    private func storeHasCategories(_ context: ModelContext) throws -> Bool {
        var descriptor = FetchDescriptor<CategoryRecord>()
        descriptor.fetchLimit = 1
        let existing: [CategoryRecord]
        do {
            existing = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "seed existence check", underlying: error)
        }
        return !existing.isEmpty
    }

    /// Inserts the catalogues and commits once.
    ///
    /// One `save` for the whole seed, so a failure leaves an empty store that the
    /// next launch will try to seed again — rather than a half-seeded one with
    /// accounts but no categories, which no guard here would ever detect.
    private func seed(context: ModelContext, now: Date) throws {
        for seeded in DefaultAccountCatalog.all {
            let record = AccountRecord()
            context.insert(record)
            record.name = seeded.name
            record.kind = seeded.kind
            record.currencyCode = seeded.currencyCode
            record.symbolName = seeded.symbolName
            record.colorHex = seeded.colorHex
            record.sortIndex = seeded.sortIndex
            record.openingBalanceMinorUnits = 0
            record.createdAt = now
        }

        for seeded in DefaultCategoryCatalog.all {
            let record = CategoryRecord()
            context.insert(record)
            record.name = seeded.name
            record.kind = seeded.kind
            record.symbolName = seeded.symbolName
            record.colorHex = seeded.colorHex
            record.isSystem = seeded.isSystem
            record.sortIndex = seeded.sortIndex
            record.createdAt = now
        }

        try context.saveOrThrow(operation: "seed default data")
    }

    private func markSeeded() {
        defaults.set(Self.currentSeedVersion, forKey: Self.seedVersionKey)
    }
}
