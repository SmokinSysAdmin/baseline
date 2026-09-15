import SwiftUI

/// Tells the user, plainly, that this session is not being saved.
///
/// ## When it appears
/// Only when `ModelContainerFactory.Resolution.isFallback` is `true` — the
/// on-disk store could not be opened and the app launched onto an in-memory one
/// instead. Everything works; nothing survives the app being closed.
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

    init() {}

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

                Text("Your saved data couldn't be opened, so the app started with an empty, temporary store. Everything here works, but nothing you enter now will still be here next time. Your existing data has not been changed or deleted.")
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
}

// No `PreviewSupport` dependency here on purpose: the banner takes no
// parameters and reads nothing from the environment, so a preview that injected
// a container would only be able to hide a regression, not catch one.
#Preview {
    VStack(spacing: 0) {
        StorageUnavailableBanner()
        Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
