import SwiftData
import XCTest
@testable import Baseline

/// Tests for ``ModelContainerFactory``'s store configuration.
///
/// ## The bug being guarded
/// ``AboutView`` tells the user, in as many words, that their ledger is kept out
/// of their iPhone's backup. Everything behind that sentence is
/// ``BackupExclusion`` and ``StoreLocation`` — and both are only reached because
/// ``ModelContainerFactory/makeConfiguration(storeURL:)`` is handed a URL that
/// came from `StoreLocation`. Delete that one line, let `ModelConfiguration` fall
/// back to its own default location, and every other test in this suite still
/// passes while the claim on screen silently becomes false. So the wiring itself
/// is asserted here, not only the parts it is made of.
///
/// ## Why the configuration and not the container
/// Building a real on-disk `ModelContainer` in a unit test would write a store
/// into the test host's own Application Support and would drag SwiftData's
/// migration machinery into a question about a file path. The configuration is
/// the object that carries the decision, so it is the thing worth asserting.
///
/// ## A recorded gap: `cloudKitDatabase`
/// ``ModelContainerFactory/makeConfiguration(storeURL:)`` passes
/// `cloudKitDatabase: .none` so that adding an iCloud entitlement for some
/// unrelated reason can never start mirroring the ledger to CloudKit. That is
/// **not** asserted below: there is no dependable, documented way to read the
/// value back off a `ModelConfiguration` and compare it, and a guessed API is
/// worse than an honest gap. The guarantee is held by the source line and its
/// comment. If a future SDK exposes the value readably, this paragraph should
/// become a test.
final class ModelContainerFactoryTests: XCTestCase {

    /// Stands in for Application Support: a unique, disposable parent directory.
    ///
    /// The real launch-path overload of `prepareStoreURL` is never called here —
    /// a unit test must not create folders in, or set backup attributes on, the
    /// host's own Application Support.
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

    // MARK: - The store location

    /// The configuration points at the URL it was given rather than quietly
    /// resolving one of its own.
    func testTheConfigurationUsesTheStoreURLItWasGiven() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        let configuration = ModelContainerFactory.makeConfiguration(storeURL: storeURL)

        XCTAssertEqual(configuration.url.lastPathComponent, StoreLocation.storeFileName)
        XCTAssertEqual(
            configuration.url.deletingLastPathComponent().lastPathComponent,
            StoreLocation.directoryName,
            "the store has to stay inside the directory that carries the exclusion"
        )
    }

    /// **The point of the file.** The directory the configured store sits in is
    /// one the filesystem itself reports as excluded from the device backup.
    ///
    /// Asserted through `BackupExclusion.isExcluded` — a real read of the real
    /// attribute — rather than by trusting that `prepareStoreURL` was called, so
    /// both halves of the wiring have to be intact for this to pass.
    func testTheConfiguredStoreSitsInsideABackupExcludedDirectory() throws {
        let storeURL = try StoreLocation.prepareStoreURL(inParentDirectory: parent)

        let configuration = ModelContainerFactory.makeConfiguration(storeURL: storeURL)

        XCTAssertTrue(
            try BackupExclusion.isExcluded(configuration.url.deletingLastPathComponent()),
            "if this fails, the About screen is making a promise the app no longer keeps"
        )
    }
}
