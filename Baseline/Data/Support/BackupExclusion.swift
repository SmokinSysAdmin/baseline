import Foundation

/// Marks a file or directory so that the device's own iCloud/Finder backup
/// skips it — and proves the mark actually landed.
///
/// ## Why set-and-verify rather than set-and-hope
/// The usual spelling of this is three lines that cannot fail visibly:
/// build a `URLResourceValues`, set `isExcludedFromBackup`, call
/// `setResourceValues`. In practice that write has several real ways to fail —
/// the path does not exist yet, the volume does not support the attribute, the
/// item is not writable — and every one of them produces an app that *says* the
/// ledger is kept out of the backup while the flag was never applied. A false
/// privacy claim with nothing in the logs is worse than no claim at all, so
/// ``exclude(_:)`` reads the value back from the filesystem and throws when the
/// read-back disagrees with what it just wrote.
///
/// ## Why the steady-state launch does no write at all
/// The attribute is persistent. On launch two and every launch after it the
/// directory is *already* excluded, so writing it again is work that cannot
/// improve anything and can still fail — and a failure here is not cosmetic: it
/// denies the user access to an intact, already-correctly-excluded ledger, with
/// no retry and nothing they can do. So ``exclude(_:)`` reads before it writes
/// and returns immediately when the flag is already set, and it also treats a
/// failed write whose read-back nevertheless reports `true` as a success. What
/// matters is the state on disk, not whether this particular call was the one
/// that put it there. The set-and-verify guarantee is untouched on the first-run
/// path, which is the only path where anything actually has to change.
///
/// ## Why the read-back builds a fresh URL
/// `URL` caches resource values it has fetched or set. Verifying through the
/// same `URL` value that `setResourceValues` mutated would confirm what this
/// code *intended*, not what the filesystem *recorded*. ``isExcluded(_:)``
/// therefore probes through a newly constructed URL, whose cache is empty.
///
/// ## Files and directories
/// Both are supported, but the app only ever excludes a directory — see
/// ``StoreLocation`` for why. Note that the attribute is stored per item: the
/// children of an excluded directory do not themselves report as excluded, and
/// they do not need to. The backup skips the directory, and everything in it
/// goes with it.
enum BackupExclusion {

    /// Why an exclusion could not be guaranteed.
    ///
    /// Both cases are fatal to the on-disk store by design: the app's promise is
    /// that the ledger is never in a backup, so a store whose exclusion cannot
    /// be proven must not be opened at all.
    enum Failure: Error, LocalizedError {
        /// The filesystem refused the attribute write. Carries the underlying
        /// Foundation error, which names the real cause (missing path, read-only
        /// volume, permissions).
        case setFailed(url: URL, underlying: Error)

        /// The write appeared to succeed but the value read back was not `true`.
        /// This is the silent-failure case the type exists to catch.
        case notApplied(url: URL)

        var errorDescription: String? {
            switch self {
            case let .setFailed(url, underlying):
                return "Could not exclude \(url.lastPathComponent) from device backup: "
                    + underlying.localizedDescription
            case let .notApplied(url):
                return "Excluding \(url.lastPathComponent) from device backup did not take effect."
            }
        }
    }

    /// Ensures `url` is excluded from the device backup, throwing unless the
    /// filesystem confirms the flag.
    ///
    /// Cheap and safe to call repeatedly on an item that is already excluded —
    /// which is the normal case, since the app calls this on every launch. An
    /// already-excluded item is answered from the read alone; nothing is written.
    ///
    /// - Parameters:
    ///   - url: An existing file or directory. A path that does not exist is an
    ///     error, never a silent no-op.
    ///   - isExcluded: How the state on disk is read. Injected **only** so a test
    ///     can stub the read-back and prove ``Failure/notApplied(url:)`` is
    ///     reachable — the silent-failure case this whole type exists to catch,
    ///     and one no real filesystem will reproduce on demand. Production call
    ///     sites use the default and should never pass this.
    /// - Throws: ``Failure/setFailed(url:underlying:)`` if the attribute write
    ///   fails and the item is still not excluded, ``Failure/notApplied(url:)`` if
    ///   the write reported success and the read-back is not `true`, or the
    ///   underlying Foundation error if the confirming read itself fails.
    static func exclude(
        _ url: URL,
        isExcluded: (URL) throws -> Bool = BackupExclusion.isExcluded
    ) throws {
        // Already done — the ordinary case from the second launch onwards. Note
        // `try?`: a probe that cannot be read is not a reason to fail here, only a
        // reason to fall through and attempt the write, which will produce a much
        // better-described error than the probe would have.
        if (try? isExcluded(url)) == true { return }

        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true

        do {
            try target.setResourceValues(values)
        } catch {
            // The write failed, but the only thing that matters is the state on
            // disk. If the item reads as excluded anyway — a race with another
            // process, a partially-applied write — the guarantee holds and there
            // is nothing to report.
            if (try? isExcluded(url)) == true { return }
            throw Failure.setFailed(url: url, underlying: error)
        }

        guard try isExcluded(url) else {
            throw Failure.notApplied(url: url)
        }
    }

    /// Reads the current exclusion state of `url`.
    ///
    /// The attribute is absent rather than `false` on an item nobody has
    /// flagged, so an absent value is reported as `false`.
    ///
    /// - Throws: The underlying Foundation error if the item cannot be read at
    ///   all — an unreadable item must not be reported as a confident `false`,
    ///   because "could not tell" and "definitely in the backup" call for
    ///   different handling.
    static func isExcluded(_ url: URL) throws -> Bool {
        // A freshly constructed URL carries no cached resource values, so this
        // reports what is on disk rather than what a previous call set.
        let probe = URL(fileURLWithPath: url.path)
        // Not optional: on the iOS 26 simulator `resourceValues` returns an
        // empty result for a missing item instead of throwing, which would read
        // as a confident `false`. Reachability throws the filesystem's own error.
        _ = try probe.checkResourceIsReachable()
        let values = try probe.resourceValues(forKeys: [.isExcludedFromBackupKey])
        return values.isExcludedFromBackup ?? false
    }
}
