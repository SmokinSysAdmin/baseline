import SwiftUI

/// The answer to "where is my money data, actually?", in plain sentences.
///
/// ## Why the copy is this careful
///
/// Everything on this screen is a claim about how the app handles personal financial
/// records, and `Baseline/Resources/PrivacyInfo.xcprivacy` is the machine-readable
/// version of the same claim: `NSPrivacyTracking` is `false`, `NSPrivacyTrackingDomains`
/// and `NSPrivacyCollectedDataTypes` are both empty, and the only accessed API
/// category declared is `UserDefaults` with reason `CA92.1`. Those two documents have
/// to agree — an App Review rejection is the *cheap* outcome of their disagreeing.
///
/// So this screen says only what the manifest already says: Baseline collects
/// nothing, tracks nothing, and sends nothing anywhere.
///
/// ## Why the backup claim can now be made
///
/// This copy went through a weaker draft, and the history matters for anyone editing
/// it. The store used to sit at SwiftData's default location with nothing setting
/// `isExcludedFromBackup`, so the ledger *was* uploaded in the iPhone's iCloud/Finder
/// backup — and the copy was rewritten to disclose that rather than deny it.
///
/// The store is no longer there. ``StoreLocation`` places it in a dedicated directory
/// and ``BackupExclusion`` marks that directory as excluded from the device backup,
/// verifying the flag by reading it back; ``ModelContainerFactory/makePersistentContainer()``
/// refuses to open an on-disk store at all if that cannot be proven, falling back to a
/// memory-only container that writes nothing. So the exclusion holds on every path the
/// app can actually take, and the screen may say so.
///
/// This was an explicit decision by the project owner, taken with the cost in full
/// view: Phase 1 has no export, so a lost, wiped or replaced phone destroys the user's
/// entire financial history with no recovery of any kind. That cost is not hidden in a
/// doc comment — it is the whole of ``limitationCard``, and the copy there was
/// sharpened rather than softened when the exclusion landed.
///
/// ## Two words in ``leadCard`` that are load-bearing
///
/// **"folder"**, not "file". The exclusion flag is on the *directory* that holds the
/// store, never on the store file, and that is the entire design: `isExcludedFromBackup`
/// is per item, and SQLite deletes and recreates the `-wal` and `-shm` sidecars — which
/// hold the most recent transactions — so a per-file flag lasts until the next
/// checkpoint and then quietly stops applying. Copy that describes a flagged *file*
/// teaches the reader (and the next editor) exactly the model ``StoreLocation`` exists
/// to prevent.
///
/// **"Nothing you record"**, not "Nothing". The ledger directory is out of the backup;
/// `Library/Preferences/<bundle>.plist` is not, and it holds the app-lock state, the
/// balances-hidden toggle, the appearance and week-start preferences and the seed
/// version. None of that is financial and none of it leaves the device by any route
/// this app controls, but it does ride along in an iCloud backup — so a device-wide
/// absolute ("nothing is sent anywhere") would be an overclaim on a screen whose whole
/// value is that it does not make any.
///
/// It deliberately does **not** claim the store is encrypted or that data can be
/// deleted on request. The first would be a claim about iOS behaviour this app
/// neither configures nor verifies, and the second implies a support channel and a
/// server-side policy — there is no backend, no contact address and no
/// privacy-policy URL anywhere in this project, which is also why there are no
/// Contact, Rate or Privacy-policy rows below. A row that opens nothing is worse than
/// an absent row.
///
/// ## Why the last card is the limitation
///
/// A privacy screen that is all reassurance reads as marketing. The honest cost of
/// keeping everything local *and* out of the backup is that this device now holds the
/// only copy that exists anywhere: there is no export, no way to move a ledger to a
/// new phone, and nothing to restore from if the phone is gone. A user deserves to
/// learn that here rather than when they upgrade.
struct AboutView: View {

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    leadCard
                    facts
                    limitationCard
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
        }
        .navigationTitle("Where your data lives")
    }

    // MARK: - Lead

    private var leadCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SymbolBadge(symbolName: "lock.fill", size: .large)

                Text("It stays on this device")
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Every entry, budget, account and category you create is written to this device and read back from it. Nothing you record is sent anywhere — there is no server and no network code in this app, and the folder your ledger lives in is marked so that your iPhone's own iCloud and Finder backups skip it too.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Facts

    private var facts: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "What that means")

            fact(
                symbolName: "info.circle.fill",
                title: "No account to create",
                detail: "There is no sign-in, no profile and no password to forget. Baseline has never asked for an email address because it has nowhere to send one."
            )

            fact(
                symbolName: "arrow.triangle.2.circlepath",
                title: "No server to sign in to",
                detail: "Baseline has no backend of any kind. Recurring items are worked out on this device, on the day they come due."
            )

            fact(
                symbolName: "eye.slash.fill",
                title: "No analytics, no tracking",
                detail: "Nothing you tap is measured and no identifier is shared with anyone. There is no third-party analytics or advertising code in this app doing it quietly either."
            )

            fact(
                symbolName: "lock.fill",
                title: "Not in your device backup",
                detail: "Your ledger is kept in a folder that is marked as excluded, so an iCloud or Finder backup of this iPhone leaves it out — your spending never rides along to Apple with the rest of the device."
            )
        }
    }

    /// One statement, as a badge and two lines.
    ///
    /// `.accessibilityElement(children: .combine)` because the title and the detail
    /// are one sentence split across two type sizes: read separately, VoiceOver stops
    /// on "No server to sign in to" as if it were a control.
    private func fact(symbolName: String, title: String, detail: String) -> some View {
        SurfaceCard {
            HStack(alignment: .top, spacing: Spacing.m) {
                SymbolBadge(symbolName: symbolName, size: .small)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title)
                        .font(Typography.label)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - The other half of the trade

    private var limitationCard: some View {
        SurfaceCard(accented: true) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("The trade")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("This device holds the only copy of your ledger. Keeping it out of your backup is what makes that true — there is no copy with Apple, no copy on a server, and this version has no export and no way to move your data to another phone. If this iPhone is lost, wiped, stolen or replaced, everything you have recorded goes with it, and restoring the phone from a backup will not bring it back.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .preferredColorScheme(.dark)
}
