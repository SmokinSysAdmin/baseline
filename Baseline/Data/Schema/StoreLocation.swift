import Foundation

/// Decides where the SwiftData store lives on disk, and guarantees that place
/// is kept out of the device backup.
///
/// ## Why a dedicated directory instead of flagging the store file
/// This is the whole reason the type exists, so it is worth stating plainly.
/// SwiftData is SQLite underneath, and SQLite in WAL mode writes two sidecar
/// files next to the store: `Baseline.store-wal` and `Baseline.store-shm`. The
/// `-wal` file holds committed transactions that have not been checkpointed
/// back into the main store yet — in other words, the most recent things the
/// user typed. Both sidecars are **deleted and recreated** across sessions and
/// checkpoints, and `isExcludedFromBackup` is a per-file attribute that dies
/// with the file it was set on. Flagging the three files individually therefore
/// works right up until the next checkpoint, after which the recreated sidecar
/// is unflagged again and quietly joins the backup.
///
/// Excluding the *containing directory* has none of that fragility. It covers
/// the store, the journal files, any `-journal` SQLite falls back to, and
/// anything a future SwiftData release decides to write alongside them —
/// including files that do not exist at the moment the flag is set. The flag is
/// applied once to a thing that is never deleted, rather than repeatedly to
/// things that are.
///
/// ## Why the app is not at the default location
/// SwiftData's default is a store file sitting directly in Application Support.
/// That is exactly the layout this type cannot use: the only way to exclude it
/// by directory would be to exclude the whole of Application Support, which
/// would drop unrelated app-support files out of the user's backup. So the
/// store is moved one level down into its own folder, and only that folder is
/// flagged.
///
/// Changing the on-disk path is normally a migration hazard. It is safe here for
/// one reason only: this app has never shipped, so there is no user's store
/// anywhere to strand. Once a build reaches a device this constant can no longer
/// be edited without a file-move migration.
///
/// "Never shipped" is not the same as "never run", though — any development or
/// TestFlight install of an earlier build still has a `default.store` sitting at
/// the old path with real entries in it and no exclusion on it. That is what
/// ``sweepLegacyStore(inParentDirectory:fileManager:)`` is for.
enum StoreLocation {

    /// The folder, inside Application Support, that holds the store and its
    /// SQLite sidecars. This is the item that carries the backup exclusion.
    static let directoryName = "BaselineStore"

    /// The store file itself, inside ``directoryName``.
    static let storeFileName = "Baseline.store"

    /// SwiftData's default store file name, which earlier builds of this app used
    /// because they passed no `url:` to `ModelConfiguration`.
    ///
    /// Kept as a constant because ``sweepLegacyStore(inParentDirectory:fileManager:)``
    /// still has to find it — see that method for why it is not deleted.
    static let legacyStoreFileName = "default.store"

    /// The SQLite sidecars that sit beside a store file. The empty string is the
    /// store itself, so one list covers all of them.
    private static let storeFileSuffixes = ["", "-wal", "-shm", "-journal"]

    /// Core Data's external-binary support directory for a store named
    /// `default.store`. It holds data attributes spilled out of the SQLite file,
    /// so it can contain real ledger content and is swept alongside the store.
    private static let legacySupportDirectoryName = ".default_SUPPORT"

    /// Creates (if needed) and backup-excludes the store directory inside
    /// `parent`, and returns the URL the store file should use.
    ///
    /// Idempotent: creating an existing directory with
    /// `withIntermediateDirectories: true` is a no-op, re-applying the exclusion
    /// to an already-excluded directory is a no-op, and the returned URL is
    /// stable. That matters because this runs on every launch, with the
    /// directory already present from the launch before.
    ///
    /// The store file itself is **not** created here. SwiftData creates and
    /// initialises it; an empty placeholder left in its path would read back as
    /// a damaged store.
    ///
    /// It also runs ``sweepLegacyStore(inParentDirectory:fileManager:)``, a
    /// best-effort pass over any store an earlier build left at SwiftData's
    /// default path in the same parent. That pass cannot throw and cannot fail a
    /// launch.
    ///
    /// - Throws: A `FileManager` error if the directory cannot be created, or a
    ///   ``BackupExclusion/Failure`` if the exclusion cannot be applied or
    ///   cannot be proven. Both are deliberately fatal to the on-disk store —
    ///   see ``ModelContainerFactory/makePersistentContainer()``.
    static func prepareStoreURL(
        inParentDirectory parent: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        let directory = parent.appendingPathComponent(directoryName, isDirectory: true)

        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: nil
        )

        try BackupExclusion.exclude(directory)

        sweepLegacyStore(inParentDirectory: parent, fileManager: fileManager)

        return directory.appendingPathComponent(storeFileName, isDirectory: false)
    }

    /// Marks a store left behind at SwiftData's default path as backup-excluded
    /// too, if one is there.
    ///
    /// ## Why this exists
    /// Every build before the store moved wrote `default.store` straight into
    /// Application Support, with nothing excluding it. Those files do not
    /// disappear when a new build starts writing somewhere else: they sit there
    /// with a real ledger in them, unflagged, and the next device backup sweeps
    /// them up — at which point the About screen's claim that the user's entries
    /// are not in their backup is false for exactly the people who have been using
    /// the app longest.
    ///
    /// ## Why it excludes rather than deletes
    /// Deleting would be tidier and is not on the table. That file is the user's
    /// financial history, this app has no export, and a bug in a path-matching
    /// rule that deletes the wrong thing is unrecoverable. Excluding it achieves
    /// the only thing that actually matters — it stops being uploaded — and leaves
    /// a future build free to migrate it into the new location.
    ///
    /// ## Why every error is swallowed
    /// This is housekeeping for a file the app no longer opens. A failure here
    /// must never be the reason a launch degrades to the in-memory container,
    /// because that would trade a working ledger for a tidier old one. It is
    /// called after the real work for the same reason.
    private static func sweepLegacyStore(inParentDirectory parent: URL, fileManager: FileManager) {
        var candidates = storeFileSuffixes.map { suffix in
            parent.appendingPathComponent(legacyStoreFileName + suffix, isDirectory: false)
        }
        candidates.append(parent.appendingPathComponent(legacySupportDirectoryName, isDirectory: true))

        for candidate in candidates where fileManager.fileExists(atPath: candidate.path) {
            try? BackupExclusion.exclude(candidate)
        }
    }

    /// The launch-path overload: resolves the app's Application Support
    /// directory and prepares the store location inside it.
    ///
    /// `create: true` is passed to `FileManager.url(for:in:appropriateFor:create:)`
    /// because Application Support is not guaranteed to exist on a fresh
    /// install — unlike Documents, iOS does not create it for you.
    static func prepareStoreURL(fileManager: FileManager = .default) throws -> URL {
        let applicationSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return try prepareStoreURL(inParentDirectory: applicationSupport, fileManager: fileManager)
    }
}
