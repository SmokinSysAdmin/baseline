import XCTest
@testable import Baseline

/// Tests for ``StoreLocation``.
///
/// ## The bug being guarded
/// SwiftData does not write one file. It writes the store *and* the SQLite
/// write-ahead log (`-wal`) and shared-memory (`-shm`) sidecars next to it, and
/// those sidecars are deleted and recreated across sessions. Any per-file
/// `isExcludedFromBackup` flag set on them is therefore temporary by
/// construction: it survives until the next checkpoint and then quietly goes
/// away, taking with it the exclusion of a file that can contain every recent
/// transaction the user entered.
///
/// The fix is structural rather than repetitive — put the store inside a
/// dedicated directory and exclude the *directory*. A directory cannot be
/// deleted out from under the flag by SQLite's journalling, and anything
/// SwiftData decides to write there in a future OS release is covered on the
/// day it appears, without this project having to learn its name.
///
/// ``testTheReturnedURLsParentDirectoryIsTheExcludedOne()`` is the test that
/// actually encodes that guarantee. If someone later "simplifies" this by
/// flagging the store file itself, that is the assertion that fails.
///
/// ## The second guarantee: the store an earlier build left behind
/// Moving the store forward protects everything written from now on and nothing
/// written before. An install of an earlier build still has `default.store` at
/// SwiftData's default path, full of real entries and carrying no exclusion, and
/// the next device backup takes it. The sweep flags it in place — never deletes
/// it — and the cases under "The store an earlier build left behind" pin both
/// halves of that.
///
/// ## Scope of the temporary directory
/// Every case runs against a scratch parent under the system temporary
/// directory. The `prepareStoreURL(fileManager:)` overload — the one that
/// resolves the real Application Support directory — is deliberately never
/// called here: a unit test must not create folders in, or set backup
/// attributes on, the host's own Application Support.
final class StoreLocationTests: XCTestCase {

    // MARK: - Scratch space

    /// Stands in for Application Support: a unique, disposable parent directory.
    private var parent: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        parent = FileManager.default
            .temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: nil
        )
    }

    override func tearDownWithError() throws {
        if let parent = parent, FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.removeItem(at: parent)
        }
        parent = nil
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func isDirectory(at url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    // MARK: - The directory

    /// The container directory has to exist before `ModelContainer` is asked to
    /// open a store inside it — SwiftData will not create intermediate
    /// directories, so a missing folder is a failed launch.
    func testPrepareCreatesTheStoreDirectory() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertTrue(
            isDirectory(at: storeURL.deletingLastPathComponent()),
            "the store's containing directory must exist as a directory, not merely as a path"
        )
    }

    /// The store must sit in a *dedicated* subdirectory rather than directly in
    /// the parent. Excluding the parent would mean excluding the whole of
    /// Application Support in the real app — far more than this app's business.
    func testTheStoreIsPlacedInASubdirectoryRatherThanTheParentItself() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)
        let directory = storeURL.deletingLastPathComponent()

        XCTAssertEqual(directory.lastPathComponent, StoreLocation.directoryName)
        XCTAssertNotEqual(
            directory.standardizedFileURL,
            parent.standardizedFileURL,
            "flagging the parent would exclude everything the app keeps in Application Support"
        )
    }

    // MARK: - The returned URL

    /// The returned URL names the store file itself, which is what
    /// `ModelConfiguration(url:)` expects — not the directory.
    func testTheReturnedURLIsNamedForTheStoreFile() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertEqual(storeURL.lastPathComponent, StoreLocation.storeFileName)
    }

    /// Preparing a location must not fabricate the store. SwiftData creates and
    /// initialises the SQLite file itself, and an empty file sitting where it
    /// expects to create one is a corrupt-store error at launch.
    func testPrepareDoesNotCreateTheStoreFileItself() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertFalse(
            FileManager.default.fileExists(atPath: storeURL.path),
            "an empty placeholder file would read to SwiftData as a damaged store"
        )
    }

    // MARK: - The backup guarantee

    /// **The point of the whole type.**
    ///
    /// The exclusion has to be on the directory that *contains* the store, so
    /// that the `-wal` and `-shm` sidecars — which do not exist yet at the
    /// moment this runs, and which are deleted and recreated repeatedly
    /// afterwards — are covered without anyone having to flag them one by one.
    func testTheReturnedURLsParentDirectoryIsTheExcludedOne() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertTrue(
            try BackupExclusion.isExcluded(storeURL.deletingLastPathComponent()),
            "the containing directory carries the flag; per-file flags vanish with the journal files"
        )
    }

    /// The parent is left alone. Stated as its own case because the failure mode
    /// is invisible in normal use: excluding Application Support wholesale would
    /// work perfectly for this app's store while quietly dropping every other
    /// app-support file from the user's backup.
    func testTheParentDirectoryIsNotExcluded() throws {
        _ = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertFalse(try BackupExclusion.isExcluded(parent))
    }

    // MARK: - Idempotence

    /// This runs on every single launch, with the directory already present and
    /// already flagged from the launch before. Both the path it answers and the
    /// exclusion it guarantees have to be stable across repeat calls — a second
    /// launch that threw, or that moved the store, would look to the user like
    /// their entire ledger had disappeared.
    func testPreparingTwiceReturnsTheSameURLAndKeepsTheDirectoryExcluded() throws {
        let first = try StoreLocation.prepareStoreURL(inParentDirectory: parent)
        let second = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertEqual(first.standardizedFileURL, second.standardizedFileURL)
        XCTAssertTrue(try BackupExclusion.isExcluded(second.deletingLastPathComponent()))
    }

    /// A repeat call must not disturb what is already in the directory. The
    /// store from the previous launch is the user's entire financial history;
    /// "prepare" is allowed to create and to flag, never to clear.
    func testPreparingAgainLeavesExistingContentsAlone() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)
        try Data("existing ledger".utf8).write(to: storeURL)

        _ = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        let contents = try Data(contentsOf: storeURL)
        XCTAssertEqual(String(decoding: contents, as: UTF8.self), "existing ledger")
    }

    // MARK: - The store an earlier build left behind

    /// Writes a plausible legacy store — the SQLite file, its two sidecars, and
    /// Core Data's external-binary support directory — directly into the parent,
    /// which is where every build before the move put them.
    @discardableResult
    private func makeLegacyStore() throws -> [URL] {
        let files = ["", "-wal", "-shm"].map { suffix in
            parent.appendingPathComponent(StoreLocation.legacyStoreFileName + suffix, isDirectory: false)
        }
        for file in files {
            try Data("legacy ledger".utf8).write(to: file)
        }

        let support = parent.appendingPathComponent(".default_SUPPORT", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        return files + [support]
    }

    /// The orphan case. A device that ran an earlier build still has a real
    /// ledger at the old default path, unexcluded, and the next device backup
    /// uploads it — which makes the About screen's claim false for exactly the
    /// people who have used the app longest. Moving the store forward is not
    /// enough on its own; the thing left behind has to be flagged too.
    func testPrepareExcludesAStoreLeftAtTheOldDefaultPath() throws {
        let legacy = try makeLegacyStore()

        _ = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        for item in legacy {
            XCTAssertTrue(
                try BackupExclusion.isExcluded(item),
                "\(item.lastPathComponent) still holds real entries and must not ride along in a backup"
            )
        }
    }

    /// Excluded, never deleted. The old file is the user's financial history,
    /// this app has no export, and a future build may want to migrate it — so the
    /// sweep is allowed to change one attribute and nothing else.
    func testPrepareDoesNotDeleteTheStoreLeftAtTheOldDefaultPath() throws {
        let legacy = try makeLegacyStore()
        let legacyStore = parent.appendingPathComponent(StoreLocation.legacyStoreFileName, isDirectory: false)

        _ = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        for item in legacy {
            XCTAssertTrue(FileManager.default.fileExists(atPath: item.path))
        }
        XCTAssertEqual(
            String(decoding: try Data(contentsOf: legacyStore), as: UTF8.self),
            "legacy ledger",
            "the sweep sets an attribute; it must not touch a byte of the file"
        )
    }

    /// The sweep still must not flag the parent itself. Stated separately because
    /// the obvious implementation of "exclude the old store and its siblings" is
    /// one path-component mistake away from excluding all of Application Support.
    func testTheLegacySweepDoesNotExcludeTheParentDirectory() throws {
        try makeLegacyStore()

        _ = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertFalse(try BackupExclusion.isExcluded(parent))
    }

    /// The ordinary case — no legacy store, nothing to sweep — must be a silent
    /// no-op rather than an error. This is what runs on every launch of every
    /// install that never saw an older build.
    func testPrepareSucceedsWhenThereIsNoLegacyStore() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        XCTAssertTrue(try BackupExclusion.isExcluded(storeURL.deletingLastPathComponent()))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: parent.appendingPathComponent(StoreLocation.legacyStoreFileName).path
            ),
            "the sweep looks for the old store; it never creates one"
        )
    }
}
