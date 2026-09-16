import Foundation
import SwiftData

/// Builds the app's `ModelContainer`.
///
/// ## No `try!` in the launch path, ever
/// The idiomatic-looking `try! ModelContainer(for: ...)` is a latent crash on
/// launch, and the conditions that trigger it are all real: a disk full
/// enough that the store cannot be created, a store file damaged by a
/// hard power loss mid-write, a store written by a *newer* build after the
/// user downgrades through TestFlight, or a schema change that SwiftData
/// cannot migrate automatically. Every one of those produces an app that
/// terminates before it draws a frame, with no way for the user to recover
/// and no way for the developer to see why. So this factory only ever
/// returns errors, and the App layer decides what to show.
///
/// ## Degraded launch instead of a crash
/// `makeResilientContainer()` implements the policy: try the on-disk store
/// first; if that fails, fall back to an in-memory container and report the
/// original error alongside it. The app then launches into a working —
/// though empty and non-persisting — session with an error banner explaining
/// that data could not be loaded, which is strictly better than a crash
/// loop: the user can still read the message, still use the UI, and
/// crucially nothing in the fallback path *writes* to the damaged store, so
/// their data is not made worse by the failed launch. Only if the in-memory
/// container also fails to build — which effectively means SwiftData itself
/// is unusable — does this type return `.failure`, and the App layer must
/// then present a static error screen with no container at all.
enum ModelContainerFactory {
    /// A successfully built container plus how it was built.
    struct Resolution {
        /// The container the app should use.
        let container: ModelContainer

        /// `true` when `container` is the in-memory fallback rather than the
        /// on-disk store. The App layer surfaces a banner when this is set,
        /// and must not present anything that implies saved data is durable.
        let isFallback: Bool

        /// The on-disk failure that forced the fallback, or `nil` on a normal
        /// launch. Kept so the banner can show a real reason and the error
        /// can be logged.
        let persistentStoreError: Error?
    }

    /// The v1 schema, resolved from `SchemaV1` rather than from a bare model
    /// list so the store records a version identifier and
    /// `BaselineMigrationPlan` has something to migrate from.
    private static func makeSchema() -> Schema {
        Schema(versionedSchema: SchemaV1.self)
    }

    /// Builds the on-disk container, throwing on failure.
    ///
    /// The schema and the migration plan are both supplied from the very
    /// first build. Passing `migrationPlan:` while `stages` is still empty
    /// costs nothing at runtime and means Phase 2 only has to append a
    /// version to the plan — never to change how the container is
    /// constructed, which would be a change to the one code path that has no
    /// safe rollback.
    ///
    /// ## Why the store is not at SwiftData's default location
    /// ``StoreLocation/prepareStoreURL(fileManager:)`` puts the store inside a
    /// dedicated directory in Application Support and marks that directory as
    /// excluded from the device backup, so the ledger is never uploaded in the
    /// iPhone's iCloud/Finder backup. Moving off the default path is what makes
    /// a *directory-level* exclusion possible — see ``StoreLocation`` for why
    /// per-file flags cannot survive SQLite's `-wal`/`-shm` churn. Changing the
    /// path is safe only because this app has never shipped, so there is no
    /// user's store anywhere to strand. A store left at the old path by an
    /// earlier development build is excluded in place by ``StoreLocation``'s
    /// legacy sweep rather than migrated.
    ///
    /// ## Failure policy: refuse the disk rather than risk the backup
    /// If the directory cannot be created, or the exclusion cannot be applied
    /// *and proven*, this function throws — and a throw here sends
    /// ``makeResilientContainer()`` down its existing in-memory fallback path.
    /// That is the deliberate side of the trade. The owner's decision is that
    /// the ledger must never sit in a backup, and the fallback container writes
    /// nothing to disk at all, so the promise holds on every path: either the
    /// store is on disk in a directory proven excluded, or there is no store on
    /// disk. The cost is a degraded, non-persisting session with an error
    /// banner, which the user can see and act on, rather than a durable store
    /// quietly contradicting what the About screen tells them.
    static func makePersistentContainer() throws -> ModelContainer {
        let storeURL = try StoreLocation.prepareStoreURL()
        return try ModelContainer(
            for: makeSchema(),
            migrationPlan: BaselineMigrationPlan.self,
            configurations: makeConfiguration(storeURL: storeURL)
        )
    }

    /// The on-disk configuration, as a separate function so a test can assert
    /// what it says without opening a container.
    ///
    /// ## Why this is not inlined
    /// The privacy claim on ``AboutView`` rests on two lines of configuration, and
    /// inlined they were untestable: a revert of either one would leave the whole
    /// suite green while the screen went on telling the user their ledger is not
    /// in their backup. Pulled out here, `ModelContainerFactoryTests` can check
    /// that the store really is inside a directory ``BackupExclusion`` reports as
    /// excluded.
    ///
    /// ## Why `cloudKitDatabase` is stated
    /// `ModelConfiguration` defaults it to `.automatic`, which means "mirror this
    /// store to CloudKit if the app's entitlements allow it". Today this app has
    /// no iCloud entitlement, so `.automatic` and `.none` behave identically —
    /// which is exactly the problem. The day anyone adds an iCloud capability for
    /// an unrelated reason, `.automatic` would start uploading the ledger to
    /// CloudKit, and nothing in the build, the tests or the UI would say so while
    /// the About screen kept promising the opposite. `.none` makes the guarantee
    /// structural rather than a side effect of an entitlements file.
    static func makeConfiguration(storeURL: URL) -> ModelConfiguration {
        ModelConfiguration(url: storeURL, cloudKitDatabase: .none)
    }

    /// Builds the on-disk container, returning the failure rather than
    /// throwing.
    ///
    /// Provided for call sites that want to branch on the outcome without a
    /// `do`/`catch` — notably tests asserting that a container can be built
    /// at all. Prefer `makeResilientContainer()` for the actual launch path,
    /// since it also supplies the fallback.
    static func makeContainer() -> Result<ModelContainer, Error> {
        do {
            return .success(try makePersistentContainer())
        } catch {
            return .failure(error)
        }
    }

    /// Builds an in-memory container for tests and SwiftUI previews.
    ///
    /// Nothing is written to disk, so each call yields an isolated, empty
    /// store — which is exactly what a test needs (no cross-test leakage, no
    /// cleanup step that can be forgotten) and what a preview needs (no
    /// chance of a preview seeding or mutating the developer's real store).
    ///
    /// Throwing rather than returning an optional is deliberate: a test that
    /// cannot build its container should fail loudly with the underlying
    /// error, and Swift Testing / XCTest both surface a thrown error cleanly.
    static func makeInMemoryContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(
            for: makeSchema(),
            migrationPlan: BaselineMigrationPlan.self,
            configurations: configuration
        )
    }

    /// The launch path: on-disk store if possible, in-memory fallback if not.
    ///
    /// Returns `.failure` only when *both* attempts fail, which means
    /// SwiftData could not stand up even a memory-backed store. In that case
    /// there is no container to hand SwiftUI and the App layer must render a
    /// container-free error screen.
    ///
    /// The fallback deliberately does **not** delete or rebuild the damaged
    /// on-disk store. Silently discarding a user's financial history to make
    /// a launch succeed is the worst possible outcome for this app; the store
    /// is left untouched so a later build, a device restore, or support can
    /// still recover it.
    static func makeResilientContainer() -> Result<Resolution, Error> {
        do {
            let container = try makePersistentContainer()
            return .success(
                Resolution(container: container, isFallback: false, persistentStoreError: nil)
            )
        } catch let persistentError {
            do {
                let fallback = try makeInMemoryContainer()
                return .success(
                    Resolution(
                        container: fallback,
                        isFallback: true,
                        persistentStoreError: persistentError
                    )
                )
            } catch {
                // Both the on-disk and the in-memory store failed. Report the
                // original on-disk error, which is the one that describes what
                // actually went wrong with the user's data.
                return .failure(persistentError)
            }
        }
    }
}
