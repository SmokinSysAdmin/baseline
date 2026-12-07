import Foundation
import SwiftData

/// Populates an empty store with the first-run accounts and categories.
///
/// ## The store is the authority; the stamp is only a record
/// `seedIfNeeded` asks the **store** whether it already has categories, and
/// nothing else decides. The `seedVersion` in `UserDefaults` is written, and is
/// repaired when it goes missing, but it is never allowed to *suppress* seeding.
/// That ordering is the whole point, and it is not free, so it is worth stating
/// why:
///
/// * **The stamp lives outside the store, and the device backup treats the two
///   differently.** `Library/Preferences/<bundle>.plist` is included in the
///   iPhone's iCloud/Finder backup; the store directory is deliberately excluded
///   from it (see ``StoreLocation``). So the *ordinary* result of restoring a new
///   phone from a backup is a restored stamp beside an absent store. A seeder
///   that trusted the stamp first would return early there and seed nothing —
///   for ever. That user would have no accounts, no categories, and no `isSystem`
///   fallback category, which is the destination
///   ``CategoryService/delete(_:reassigningTo:)`` needs; that service would fall
///   through its `nil`-destination branch for the life of the install. This is
///   not an exotic case, it is what happens every time somebody upgrades a phone.
/// * **Re-seeding an empty store cannot surprise anybody, because a seeded store
///   can never become empty.** ``CategoryService/delete(_:reassigningTo:)``
///   refuses to delete a category with `isSystem == true`, nothing else anywhere
///   in the app deletes a `CategoryRecord`, and no relationship cascades into
///   one — `CategoryRecord`'s inverses are all `.nullify`. The seed always
///   inserts exactly one `isSystem` row, so after one successful seed the
///   existence check can never read `false` again. **The guard order below
///   depends on that invariant**: if a future build ever makes the system
///   category deletable, this must become a narrow repair that restores only the
///   fallback category, not the whole catalogue, or a user who deliberately
///   cleared their categories would find all seventeen back on the next launch.
/// * **The cost is one fetch per launch.** `fetchLimit = 1` makes it a single-row
///   lookup rather than a count, and it is paid once, on a launch that is already
///   opening a store. That is the right price for not having a permanently
///   unseeded install.
///
/// The stamp is kept because a future seed version that needs to *add* rows to an
/// already-seeded store has to know what a given store has already seen, and
/// there is nowhere else that answer is recorded.
///
/// ## Called more than once
/// All of this matters because **this code will be called more than once.** SwiftUI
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
    nonisolated static let seedVersionKey = "baseline.data.seedVersion"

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

    /// Seeds the store if the store itself is empty, and does nothing otherwise.
    ///
    /// The `UserDefaults` stamp is deliberately not consulted as a reason to skip
    /// — see this type's doc comment for the restored-phone failure that makes
    /// the store the authority.
    ///
    /// - Parameters:
    ///   - context: The container's `mainContext`.
    ///   - now: Stamped onto every seeded record's `createdAt`. Injected with a
    ///     `Date()` default so a test can pin the timestamps; this is the one
    ///     place in the type that reads a clock.
    func seedIfNeeded(context: ModelContext, now: Date = Date()) throws {
        if try storeHasCategories(context) {
            // The store is already populated, whatever the stamp says. Write the
            // stamp — repairing it if a defaults reset or a fresh install lost
            // it — and insert nothing: adding a second set of categories to a
            // store the user has been using would be far worse than a redundant
            // fetch.
            markSeeded()
            return
        }

        try seed(context: context, now: now)
        markSeeded()
    }

    // MARK: - Private

    /// Whether any category exists.
    ///
    /// Categories rather than accounts or transactions, because categories are the
    /// one table with a row that cannot be removed: the seed inserts exactly one
    /// `isSystem` category and `CategoryService.delete` refuses to delete it, so
    /// "has categories" is equivalent to "has been seeded" in a way that "has
    /// accounts" is not — every seeded account can legitimately be deleted.
    /// `fetchLimit = 1` makes this a single-row lookup rather than a count over
    /// the table.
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
