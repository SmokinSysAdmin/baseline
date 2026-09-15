import SwiftUI

/// The app's name, set in the app's own type.
///
/// Lives in this file rather than in its own because it exists to serve the two
/// screens that must show something recognisable while showing *nothing* — this
/// cover and ``LockScreenView``. Both need an identity mark and neither may
/// render data, so one small shared mark is the whole requirement.
///
/// The letter-spacing is the only deliberately "designed" thing about it: at
/// title weight in a rounded face, a touch of tracking is what separates a
/// wordmark from a heading that happens to be the app's name.
struct AppWordmark: View {

    /// `false` renders the mark at row scale, for use inside a smaller container.
    private let prominent: Bool

    init(prominent: Bool = true) {
        self.prominent = prominent
    }

    var body: some View {
        Text("Baseline")
            .font(prominent ? Typography.titleL : Typography.titleM)
            .tracking(Spacing.hair)
            .foregroundStyle(Palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// An opaque screen shown whenever the app is not active.
///
/// ## What this actually prevents
///
/// iOS photographs the app's window to build the card shown in the app switcher,
/// and it takes that photograph during the transition out — while the scene is
/// `.inactive`, before it reaches `.background`. Anything on screen at that
/// instant is written to disk and shown to whoever next double-taps the home
/// indicator, including a shoulder-surfer holding an unlocked phone. Account
/// balances are exactly the thing that must not end up there.
///
/// ## Why it is unconditional
///
/// It does **not** consult ``SettingsStore/appLockEnabled``. The snapshot is taken
/// whether or not the user armed the app lock, and someone who never turned the
/// lock on has not thereby agreed to have their balances cached in the app
/// switcher. Making the cover conditional would mean the default configuration is
/// the leaky one.
///
/// ## Why it has no data of its own
///
/// No figures, no `@Query`, no store access — deliberately. A cover that fetched
/// anything could render a partially-loaded balance in the very frame it exists to
/// keep private, and a cover that cannot fail is worth more than a cover that
/// looks nicer.
struct PrivacyCoverView: View {

    var body: some View {
        ZStack {
            // `Palette.canvas` at full opacity, painted before the wordmark, so
            // the layer underneath is genuinely hidden rather than tinted. A
            // translucent material here would still hand the snapshot a blurred
            // but readable set of numbers.
            Palette.canvas

            VStack(spacing: Spacing.m) {
                Image(systemName: IconCatalog.resolved("lock.fill"))
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.brand)
                    .accessibilityHidden(true)

                AppWordmark()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        // The cover is scenery, not content. Without this, VoiceOver can still
        // reach the view hierarchy the cover is sitting on top of.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Baseline is hidden")
    }
}

#Preview {
    PrivacyCoverView()
        .preferredColorScheme(.dark)
}
