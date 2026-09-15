import SwiftUI

/// What the user sees while the app is locked.
///
/// ## Tone
///
/// Calm, and short. Being asked for Face ID on opening a finance app is the most
/// routine thing that happens here — it is not a security incident, and nothing on
/// this screen should suggest otherwise. No warning colours, no shield iconography,
/// no "access denied". One line of copy, one button, and the system sheet does the
/// rest.
///
/// ## Why `.task` starts the attempt
///
/// The overwhelmingly common case is: the user opened the app because they want to
/// use it. Making them tap a button first to get to a prompt they were always going
/// to accept adds a step to every single launch. So the attempt begins as the screen
/// appears, and the button exists for the second and later attempts.
///
/// `.task` and not `.onAppear`: the call is `async`, and `.task` gives it a
/// lifetime tied to the view — if the screen goes away mid-attempt the work is
/// cancelled with it, rather than resolving into a controller nobody is watching.
/// It also runs **once per appearance**, which is what stops a redraw from firing a
/// second prompt.
///
/// ## Why the button is always enabled
///
/// A cancellation is retryable by design, and it is the outcome that leaves no
/// message on screen. If the button were disabled while nothing appeared to be
/// wrong, the screen would be a dead end. ``AppLockController`` holds the
/// re-entrancy guard, so a tap during an in-flight attempt is absorbed there rather
/// than being prevented here with view state that can drift out of sync.
struct LockScreenView: View {

    private let controller: AppLockController

    init(controller: AppLockController) {
        self.controller = controller
    }

    var body: some View {
        ZStack {
            Palette.canvas
                .ignoresSafeArea()

            VStack(spacing: Spacing.xl) {
                Spacer(minLength: Spacing.section)

                header

                if let message = controller.lastFailureMessage {
                    // Only ever non-nil after a genuine `.failed` outcome. A
                    // cancellation deliberately leaves this alone, so tapping
                    // Cancel does not produce a red strip.
                    ErrorBanner(message: message)
                }

                Spacer(minLength: Spacing.section)

                unlockButton
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.xxl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            await controller.authenticate()
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: IconCatalog.resolved("lock.fill"))
                .font(Typography.displayAmount)
                .foregroundStyle(Palette.brand)
                // Hidden from VoiceOver: the copy underneath already says the
                // app is locked, and a second "lock" announcement is noise.
                .accessibilityHidden(true)

            AppWordmark()

            Text("Your ledger is waiting behind a quick check.")
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                // Lets the sentence wrap instead of shrinking to one line, which
                // is what it would otherwise do at large Dynamic Type sizes.
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var unlockButton: some View {
        Button {
            Task { await controller.authenticate() }
        } label: {
            Text(buttonTitle)
        }
        .buttonStyle(PrimaryButtonStyle())
    }

    /// Deliberately says "Unlock" rather than naming the sensor.
    ///
    /// ``BiometryKind/unlockPhrase`` exists and would give "Unlock with Face ID",
    /// but reading it here would mean this view depends on the authenticator as
    /// well as on the controller — a second thing for every call site and every
    /// preview to wire up — and the sensor name can change between the moment it
    /// is read and the moment the sheet appears. The system's own sheet already
    /// shows which sensor it is using, in Apple's wording, so the button does not
    /// need to guess.
    ///
    /// While an attempt is in flight the title changes instead of the button being
    /// disabled: the control stays where it is, at the same size, so the layout
    /// does not twitch every time the sheet opens.
    private var buttonTitle: String {
        controller.phase == .authenticating ? "Waiting for you…" : "Unlock"
    }
}

#Preview("Locked") {
    LockScreenView(
        controller: AppLockController(
            authenticator: StubAuthenticator(fallbackOutcome: .cancelled),
            settings: InMemorySettingsStore(appLockEnabled: true)
        )
    )
    .preferredColorScheme(.dark)
}

#Preview("After a failure") {
    LockScreenView(
        controller: AppLockController(
            authenticator: StubAuthenticator(fallbackOutcome: .failed("Face ID didn't recognise you. Try again.")),
            settings: InMemorySettingsStore(appLockEnabled: true)
        )
    )
    .preferredColorScheme(.dark)
}
