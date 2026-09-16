import SwiftData
import XCTest
@testable import Baseline

/// Tests for ``DataSeeder``.
///
/// ## The bug being guarded
/// The seeder answers one question — *does this store still need its first-run
/// accounts and categories?* — and it has two possible sources for the answer: a
/// version stamp in `UserDefaults`, and the store itself. Those two live in
/// different files, and the device backup treats them differently:
/// `Library/Preferences/<bundle>.plist` is backed up, while the store directory
/// is deliberately excluded (see ``StoreLocation``). So the *ordinary* outcome of
/// restoring a new phone from an iCloud backup is a restored stamp sitting beside
/// an absent store.
///
/// An implementation that trusts the stamp first returns early on that phone and
/// seeds nothing, for ever: no accounts, no categories, and — worst — no
/// `isSystem` fallback category, which is the destination
/// ``CategoryService/delete(_:reassigningTo:)`` reassigns orphaned transactions
/// to. ``testSeedsWhenTheStampSaysSeededButTheStoreIsEmpty()`` is the case that
/// encodes the correct precedence, and it is the reason the guards are ordered
/// the way they are.
///
/// ## Why re-seeding an empty store is always safe
/// The store-first guard can only re-seed a store with zero categories, and a
/// store that has been seeded once can never get back to zero:
/// ``CategoryService/delete(_:reassigningTo:)`` refuses to delete an `isSystem`
/// row, no other code path deletes a `CategoryRecord`, and nothing cascades into
/// one. ``testTheSeededCatalogueContainsExactlyOneSystemCategory()`` pins that
/// invariant here, because the guard order depends on it.
@MainActor
final class DataSeederTests: XCTestCase {

    // MARK: - Fixture

    /// One test's world: an empty in-memory store and a private `UserDefaults`
    /// suite, neither of which any other test can see.
    ///
    /// Never `UserDefaults.standard`: the stamp key is a real key this app writes
    /// on a real device, and a test that set it in the shared domain would change
    /// the behaviour of whatever ran next — including the developer's own
    /// simulator install.
    ///
    /// The container is held rather than only its context, because a `ModelContext`
    /// does not keep its container alive and a released container takes the store
    /// with it mid-test.
    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let defaults: UserDefaults
        let seeder: DataSeeder

        func categories() throws -> [CategoryRecord] {
            try context.fetch(FetchDescriptor<CategoryRecord>())
        }

        func accounts() throws -> [AccountRecord] {
            try context.fetch(FetchDescriptor<AccountRecord>())
        }

        var storedSeedVersion: Int {
            defaults.integer(forKey: DataSeeder.seedVersionKey)
        }
    }

    /// Built per test rather than in a `setUp` override, matching the rest of this
    /// suite: the fixture is a value the test can hold, and the defaults suite is
    /// torn down through `addTeardownBlock` so a failing assertion cannot leave a
    /// preferences file behind on the runner.
    private func makeFixture() throws -> Fixture {
        let suiteName = "baseline.tests.seeder.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let container = try ModelContainerFactory.makeInMemoryContainer()
        return Fixture(
            container: container,
            context: container.mainContext,
            defaults: defaults,
            seeder: DataSeeder(defaults: defaults)
        )
    }

    // MARK: - First run

    /// The ordinary first launch: nothing in the store, nothing in defaults.
    func testSeedsAnEmptyStoreOnAFirstLaunch() throws {
        let fixture = try makeFixture()

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(try fixture.categories().count, DefaultCategoryCatalog.all.count)
        XCTAssertEqual(try fixture.accounts().count, DefaultAccountCatalog.all.count)
        XCTAssertEqual(
            fixture.storedSeedVersion,
            DataSeeder.currentSeedVersion,
            "the stamp is still written; it is just no longer what the decision is made on"
        )
    }

    /// The seeded catalogue has to contain exactly one `isSystem` row.
    ///
    /// Two invariants in one assertion. It is the row `CategoryService` reassigns
    /// to when a category is deleted without a nominated destination, so its
    /// absence leaves that service permanently falling through its `nil` branch —
    /// and it is also the row that makes the store-first guard safe, because a
    /// row that cannot be deleted means a seeded store can never read as empty.
    func testTheSeededCatalogueContainsExactlyOneSystemCategory() throws {
        let fixture = try makeFixture()

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        let systemRows = try fixture.categories().filter(\.isSystem)
        XCTAssertEqual(systemRows.count, 1)
        XCTAssertEqual(systemRows.first?.name, DefaultCategoryCatalog.uncategorized.name)
    }

    /// Timestamps come from the injected clock, not from `Date()`.
    func testSeededRecordsCarryTheInjectedTimestamp() throws {
        let fixture = try makeFixture()
        let now = TestCalendar.date(2025, 3, 14, hour: 9)

        try fixture.seeder.seedIfNeeded(context: fixture.context, now: now)

        XCTAssertTrue(try fixture.categories().allSatisfy { $0.createdAt == now })
        XCTAssertTrue(try fixture.accounts().allSatisfy { $0.createdAt == now })
    }

    // MARK: - The restored-phone case

    /// **The regression this file exists for.**
    ///
    /// A phone restored from an iCloud or Finder backup gets
    /// `Library/Preferences/<bundle>.plist` back — including the seed stamp — but
    /// not the store directory, which is excluded from that backup on purpose. So
    /// the app launches with a stamp that says "already seeded" over a store with
    /// nothing in it.
    ///
    /// If the stamp is consulted first, the seeder returns early and that phone is
    /// never seeded again: no accounts, no categories, and no `isSystem` fallback
    /// for the lifetime of the install. The store has to be the authority.
    func testSeedsWhenTheStampSaysSeededButTheStoreIsEmpty() throws {
        let fixture = try makeFixture()
        fixture.defaults.set(DataSeeder.currentSeedVersion, forKey: DataSeeder.seedVersionKey)

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(
            try fixture.categories().count,
            DefaultCategoryCatalog.all.count,
            "a restored stamp must never suppress the seeding of an empty store"
        )
        XCTAssertEqual(try fixture.accounts().count, DefaultAccountCatalog.all.count)
        XCTAssertTrue(
            try fixture.categories().contains(where: \.isSystem),
            "without the isSystem row, CategoryService.delete has no destination for ever"
        )
    }

    /// The same failure with a *newer* stamp than this build writes — a phone
    /// restored from a backup taken on a later version of the app. Still empty,
    /// still has to be seeded.
    func testSeedsWhenTheStampIsFromALaterVersionButTheStoreIsEmpty() throws {
        let fixture = try makeFixture()
        fixture.defaults.set(DataSeeder.currentSeedVersion + 5, forKey: DataSeeder.seedVersionKey)

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(try fixture.categories().count, DefaultCategoryCatalog.all.count)
    }

    // MARK: - Not seeding twice

    /// The common case on every launch after the first: the store already has
    /// categories, so nothing is inserted.
    func testDoesNotSeedAStoreThatAlreadyHasCategories() throws {
        let fixture = try makeFixture()
        try fixture.seeder.seedIfNeeded(context: fixture.context)
        let afterFirst = try fixture.categories().count

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(try fixture.categories().count, afterFirst)
        XCTAssertEqual(try fixture.accounts().count, DefaultAccountCatalog.all.count)
    }

    /// Duplicate seeding must not happen even when the stamp is missing — a store
    /// restored with data beside a defaults domain that was reset. Two of every
    /// category is a mess the user has to clean up by hand.
    func testDoesNotSeedTwiceWhenTheStampIsMissingButTheStoreIsPopulated() throws {
        let fixture = try makeFixture()
        try fixture.seeder.seedIfNeeded(context: fixture.context)
        fixture.defaults.removeObject(forKey: DataSeeder.seedVersionKey)

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(try fixture.categories().count, DefaultCategoryCatalog.all.count)
        XCTAssertEqual(try fixture.accounts().count, DefaultAccountCatalog.all.count)
    }

    /// And that launch repairs the stamp rather than leaving it missing, so the
    /// record of which seed version this store has seen is restored for a future
    /// versioned seed.
    func testRepairsAMissingStampWhenTheStoreIsAlreadyPopulated() throws {
        let fixture = try makeFixture()
        try fixture.seeder.seedIfNeeded(context: fixture.context)
        fixture.defaults.removeObject(forKey: DataSeeder.seedVersionKey)
        XCTAssertEqual(fixture.storedSeedVersion, 0)

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(fixture.storedSeedVersion, DataSeeder.currentSeedVersion)
    }

    /// A user-created category is enough to make the store "populated". This is
    /// the deliberate limit of the store-first guard: it cannot tell a seeded
    /// store from one the user built by hand, and it does not need to — either
    /// way there are categories to work with and nothing should be inserted.
    func testAStoreWithOnlyAUserCreatedCategoryIsNotSeeded() throws {
        let fixture = try makeFixture()
        let record = CategoryRecord()
        fixture.context.insert(record)
        record.name = "Boat"
        record.kind = .expense
        record.symbolName = "cart.fill"
        record.colorHex = "#1F6F78"
        record.sortIndex = 0
        record.createdAt = Date()
        try fixture.context.save()

        try fixture.seeder.seedIfNeeded(context: fixture.context)

        XCTAssertEqual(try fixture.categories().count, 1)
        XCTAssertEqual(try fixture.accounts().count, 0)
    }
}
