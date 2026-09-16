import XCTest
@testable import Baseline

/// Tests for ``BackupExclusion``.
///
/// ## The bug being guarded
/// The failure this type exists to prevent is silent by construction: setting
/// `isExcludedFromBackup` is a filesystem attribute write that can fail — on a
/// path that does not exist, on a volume that does not support the attribute,
/// on an item the process cannot write to — and the ordinary "set it and move
/// on" spelling reports none of that. The app would then go on telling the user
/// their ledger is kept out of the device backup while the flag was never
/// applied, which is the worst kind of privacy bug: a false promise in the UI
/// with nothing in the logs.
///
/// So every case below is really one question asked twice — *did the write land,
/// and can we prove it by reading it back?* ``BackupExclusion/exclude(_:)`` is
/// specified to verify its own work and throw when the read-back disagrees.
///
/// ## Why the read-back is injectable
/// ``BackupExclusion/exclude(_:isExcluded:)`` takes the read as a defaulted
/// parameter. That exists for the tests and for nothing else: the two most
/// important cases here — a write that reports success while the flag is not set,
/// and an item that is already excluded so no write should happen at all — cannot
/// be staged on a real filesystem. Production call sites pass nothing and get
/// ``BackupExclusion/isExcluded(_:)``.
///
/// ## What is deliberately not asserted
/// There is no test claiming that a *child* of an excluded directory reports
/// `isExcluded == true`. It does not, and that is correct: the flag is stored
/// per item, and the backup daemon's behaviour of skipping everything inside an
/// excluded directory is a property of the daemon, not of the children's
/// attributes. Asserting otherwise would encode a misunderstanding into the
/// suite. The directory-level guarantee is exercised in
/// ``StoreLocationTests`` instead, where it belongs.
final class BackupExclusionTests: XCTestCase {

    // MARK: - Scratch space

    /// A private directory under the system temporary directory, unique per
    /// test, created in `setUpWithError` and destroyed in `tearDownWithError`.
    ///
    /// Tests must never touch the real Application Support directory: marking
    /// the developer's or the CI runner's own files as backup-excluded is a
    /// side effect a unit test has no business having.
    private var scratch: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        scratch = FileManager.default
            .temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: scratch,
            withIntermediateDirectories: true,
            attributes: nil
        )
    }

    override func tearDownWithError() throws {
        if let scratch = scratch, FileManager.default.fileExists(atPath: scratch.path) {
            try FileManager.default.removeItem(at: scratch)
        }
        scratch = nil
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    /// Writes a small real file into the scratch directory and returns its URL.
    private func makeFile(named name: String = "ledger.store") throws -> URL {
        let url = scratch.appendingPathComponent(name, isDirectory: false)
        try Data("baseline".utf8).write(to: url)
        return url
    }

    /// Creates a real subdirectory of the scratch directory and returns its URL.
    private func makeDirectory(named name: String = "BaselineStore") throws -> URL {
        let url = scratch.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: nil
        )
        return url
    }

    // MARK: - Reading the flag

    /// The baseline the whole feature is measured against: a file nobody has
    /// touched is *in* the backup. If this ever passed vacuously — because the
    /// reader returned `true` for an absent attribute, say — every other test
    /// here would pass without proving anything.
    func testAFreshFileIsNotExcludedFromBackup() throws {
        let file = try makeFile()

        XCTAssertFalse(
            try BackupExclusion.isExcluded(file),
            "a newly written file has no exclusion attribute, so it is backed up"
        )
    }

    /// The attribute is genuinely absent rather than `false` on a fresh item, so
    /// the reader has to supply the default. A reader that propagated `nil` as
    /// an error, or trapped on it, would make the ordinary case unusable.
    func testAFreshDirectoryIsNotExcludedFromBackup() throws {
        let directory = try makeDirectory()

        XCTAssertFalse(try BackupExclusion.isExcluded(directory))
    }

    // MARK: - Applying the flag

    /// The core behaviour: after `exclude`, the item reports as excluded.
    ///
    /// Read back through a *separate* call rather than through the same `URL`
    /// value that `exclude` mutated, because `URL` caches resource values — a
    /// verification that consulted the cache would confirm what the code
    /// intended rather than what the filesystem recorded.
    func testExcludeMarksAFileAsExcluded() throws {
        let file = try makeFile()

        try BackupExclusion.exclude(file)

        XCTAssertTrue(try BackupExclusion.isExcluded(file))
    }

    /// Directories are the case the app actually uses: ``StoreLocation`` flags
    /// the folder that holds the store, never the store file on its own.
    func testExcludeMarksADirectoryAsExcluded() throws {
        let directory = try makeDirectory()

        try BackupExclusion.exclude(directory)

        XCTAssertTrue(try BackupExclusion.isExcluded(directory))
    }

    // MARK: - Failure

    /// A path that does not exist must be an error, not a no-op.
    ///
    /// This is the case that would otherwise produce the false promise: the app
    /// computes a store directory, something goes wrong before it is created,
    /// the exclusion "succeeds" against nothing, and the About screen goes on
    /// claiming the ledger is out of the backup. Throwing here is what lets
    /// `ModelContainerFactory` fall back to a memory-only container instead.
    ///
    /// The *identity* of the error is asserted, not merely that something was
    /// thrown. `XCTAssertThrowsError` on its own would keep passing if a later
    /// refactor threw for some unrelated reason before it ever reached the
    /// filesystem — which is precisely how a guarantee quietly stops being tested.
    func testExcludeThrowsSetFailedForAURLThatDoesNotExist() {
        let missing = scratch.appendingPathComponent("nothing-here", isDirectory: false)

        XCTAssertThrowsError(
            try BackupExclusion.exclude(missing),
            "excluding a non-existent path has to fail loudly; a silent success is a false privacy claim"
        ) { error in
            guard let failure = error as? BackupExclusion.Failure else {
                return XCTFail("expected a BackupExclusion.Failure, got \(error)")
            }
            guard case .setFailed(let url, _) = failure else {
                return XCTFail("expected .setFailed, got \(failure)")
            }
            XCTAssertEqual(url.lastPathComponent, "nothing-here")
        }
    }

    /// **The silent-failure case the type exists to catch.**
    ///
    /// No real filesystem will accept an attribute write and then report the
    /// attribute as unset on demand, so this is the one case that cannot be
    /// provoked with a temp directory — and without it the read-back verification
    /// could be deleted tomorrow and every other test here would stay green while
    /// the app resumed making a privacy claim it no longer checks. The read is
    /// injectable for exactly this, and for nothing else.
    func testExcludeThrowsNotAppliedWhenTheReadBackDoesNotConfirmTheFlag() throws {
        let directory = try makeDirectory()

        XCTAssertThrowsError(
            try BackupExclusion.exclude(directory, isExcluded: { _ in false }),
            "a write that reports success while the flag is not set must not pass as excluded"
        ) { error in
            guard let failure = error as? BackupExclusion.Failure else {
                return XCTFail("expected a BackupExclusion.Failure, got \(error)")
            }
            guard case .notApplied(let url) = failure else {
                return XCTFail("expected .notApplied, got \(failure)")
            }
            XCTAssertEqual(url.standardizedFileURL, directory.standardizedFileURL)
        }
    }

    /// Reading is held to the same standard: an absent item is an error rather
    /// than a confident `false`, so a caller cannot mistake "could not tell" for
    /// "definitely backed up". The error is the filesystem's own, deliberately
    /// not wrapped — the caller needs the real reason, and `exclude` is the only
    /// place that adds a `Failure` around it.
    func testIsExcludedThrowsTheFilesystemsErrorForAURLThatDoesNotExist() {
        let missing = scratch.appendingPathComponent("nothing-here", isDirectory: false)

        XCTAssertThrowsError(try BackupExclusion.isExcluded(missing)) { error in
            XCTAssertFalse(
                error is BackupExclusion.Failure,
                "the reader reports what the filesystem said; it does not invent a Failure case"
            )
        }
    }

    // MARK: - The steady-state launch does not write

    /// From the second launch onwards the directory is already excluded, and an
    /// attribute write then has nothing to gain and a launch to lose: a transient
    /// failure would lock the user out of an intact, already-protected ledger.
    ///
    /// Proving a *negative* — that no write happened — needs a path where a write
    /// could not possibly succeed. A non-existent URL is that path: if `exclude`
    /// still called `setResourceValues` it would throw ``BackupExclusion/Failure``,
    /// so returning quietly is the proof.
    func testExcludeDoesNotWriteWhenTheItemAlreadyReportsAsExcluded() {
        let missing = scratch.appendingPathComponent("nothing-here", isDirectory: false)

        XCTAssertNoThrow(
            try BackupExclusion.exclude(missing, isExcluded: { _ in true }),
            "an item that already reports as excluded must be left alone, not written to again"
        )
    }

    /// And if a write does fail while the item reads as excluded anyway — a race
    /// with another process, a partially applied write — the guarantee holds and
    /// there is nothing to report. What matters is the state on disk, not which
    /// call put it there.
    func testExcludeSucceedsWhenTheWriteFailsButTheItemIsExcludedRegardless() {
        let missing = scratch.appendingPathComponent("nothing-here", isDirectory: false)

        var probeCount = 0
        // `false` first, so the write is attempted and fails; `true` afterwards,
        // standing in for a flag that is set on disk despite the failed write.
        let probe: (URL) throws -> Bool = { _ in
            probeCount += 1
            return probeCount > 1
        }

        XCTAssertNoThrow(try BackupExclusion.exclude(missing, isExcluded: probe))
        XCTAssertEqual(probeCount, 2, "the failed write must be re-checked against the filesystem, once")
    }

    // MARK: - Idempotence

    /// `StoreLocation.prepareStoreURL` runs on *every* launch, so `exclude` is
    /// called against an already-excluded directory far more often than against
    /// a fresh one. Re-applying the flag must be a quiet no-op rather than an
    /// error, or the second launch of the app fails where the first succeeded.
    func testExcludingTwiceIsSafeAndLeavesTheItemExcluded() throws {
        let directory = try makeDirectory()

        try BackupExclusion.exclude(directory)
        try BackupExclusion.exclude(directory)

        XCTAssertTrue(try BackupExclusion.isExcluded(directory))
    }

    /// Excluding an item does not disturb its siblings. Cheap to check, and it
    /// catches the class of mistake where the flag is applied to the parent
    /// directory by accident — which in the real app would mean flagging all of
    /// Application Support rather than one folder inside it.
    func testExcludingOneItemDoesNotExcludeItsSiblings() throws {
        let excluded = try makeFile(named: "excluded.store")
        let sibling = try makeFile(named: "sibling.store")

        try BackupExclusion.exclude(excluded)

        XCTAssertTrue(try BackupExclusion.isExcluded(excluded))
        XCTAssertFalse(try BackupExclusion.isExcluded(sibling))
        XCTAssertFalse(
            try BackupExclusion.isExcluded(scratch),
            "the containing directory must be untouched; flagging it would be flagging Application Support in the real app"
        )
    }
}
