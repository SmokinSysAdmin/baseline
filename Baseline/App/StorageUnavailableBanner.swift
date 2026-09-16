import SwiftUI

/// Tells the user, plainly, that this session is not being saved.
///
/// ## When it appears
/// Only when `ModelContainerFactory.Resolution.isFallback` is `true` — the app
/// launched onto an in-memory container instead of the on-disk store. Everything
/// works; nothing survives the app being closed.
///
/// ## Why it needs a ``Cause``
/// Two different things send the app down that path, and one sentence cannot
/// describe both without lying about one of them. Either the store could not be
/// *opened* (damaged file, full disk, a schema the build cannot migrate), or the
/// store was fine and the app *declined* to open it because it could not prove
/// the store directory was excluded from the device backup (see
/// ``BackupExclusion``). Telling a user in the second case that "your saved data
/// couldn't be opened" is false and frightening — nothing is wrong with their
/// ledger — and telling a user in the first case that their data is intact when
/// the store is damaged is false in the other direction. So the caller says which
/// happened and the copy follows.
///
/// ## Why it cannot be dismissed
/// Because the condition it reports does not go away, and the consequence of
/// forgetting it is losing work. A dismissible banner would be tapped away in
/// the first two seconds, after which the app looks exactly like a healthy one:
/// transactions can be entered, budgets appear to update, and all of it
/// evaporates on the next launch. Anything the user does in this session is
/// worth warning about for the whole session.
///
/// ## Why it does not offer to fix anything
/// There is nothing safe to offer. The only "repair" available would be deleting
/// the damaged store, and a budgeting app that throws away a user's financial
/// history to make itself start cleanly has done the worst thing it could do.
/// The store is left untouched so a later build or a device restore can still
/// recover it — see `ModelContainerFactory`.
///
/// Tone is deliberately calm and specific: `Palette.caution` rather than
/// `Palette.negative`, no exclamation marks, and a concrete instruction ("don't
/// rely on anything you enter now") instead of an apology.
struct StorageUnavailableBanner: View {

    /// Why this session is not being saved.
    ///
    /// Deliberately only two cases, and deliberately not carrying the underlying
    /// error: the banner is user-facing copy, and a `SwiftData` or `NSError`
    /// description belongs in the log (``BaselineApp`` writes it there), not on a
    /// budgeting screen.
    enum Cause {
        /// The on-disk store exists but could not be opened — damaged file, no
        /// space, or a store written by a build this one cannot migrate from.
        case storeUnreadable

        /// The store was never opened, because the app could not confirm its
        /// directory is excluded from the device backup. Nothing is wrong with
        /// the user's data; the app refused the disk rather than quietly break
        /// the promise the About screen makes.
        case backupProtectionUnavailable
    }

    private let cause: Cause

    init(cause: Cause) {
        self.cause = cause
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: IconCatalog.resolved("exclamationmark.triangle.fill"))
                .font(Typography.label)
                .foregroundStyle(Palette.caution)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Working without saving")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.l)
        .background(Palette.caution.opacity(0.14))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.caution.opacity(0.45))
                .frame(height: Spacing.hairlineWidth)
        }
        // One element, read as one sentence: a screen reader should not have to
        // walk an icon, a heading and a paragraph to learn that data is not
        // being saved.
        .accessibilityElement(children: .combine)
    }

    /// The sentence under the heading, chosen by ``cause``.
    ///
    /// Both endings say the same operative thing — nothing entered now will
    /// survive — because that is what the user has to act on. They differ on what
    /// happened to the data already on the device, which is the part a user will
    /// otherwise assume the worst about.
    private var detail: String {
        switch cause {
        case .storeUnreadable:
            return "Your saved data couldn't be opened, so the app started with an empty, temporary store. Everything here works, but nothing you enter now will still be here next time. Your existing data has not been changed or deleted."
        case .backupProtectionUnavailable:
            return "Baseline couldn't confirm your data would be kept out of your iPhone's backup, so it hasn't saved anything to this device. Everything here works, but nothing you enter now will still be here next time. Restarting usually clears it."
        }
    }
}

// No `PreviewSupport` dependency here on purpose: the banner reads nothing from
// the environment, so a preview that injected a container would only be able to
// hide a regression, not catch one. Both causes are shown, because the whole
// point of the type is that they read differently.
#Preview {
    VStack(spacing: 0) {
        StorageUnavailableBanner(cause: .storeUnreadable)
        StorageUnavailableBanner(cause: .backupProtectionUnavailable)
        Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
