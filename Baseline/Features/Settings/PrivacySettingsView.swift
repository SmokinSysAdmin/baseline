import SwiftUI

/// The two privacy controls the app actually has, and one statement about the one
/// it does not offer as a control.
///
/// ## Why the app-lock toggle is not bound to the preference
///
/// `AppLockController.isLockEnabled`'s setter persists unconditionally — no
/// verification of any kind. A `Toggle` bound straight to it arms the lock on a
/// mis-tap, and the user finds out at the *next launch*, which is the moment they can
/// do least about it. ``AppLockSettingsViewModel`` exists to invert that order: ask
/// first, persist only on `.success`. This screen therefore binds to a hand-built
/// `Binding` whose setter *starts a flow* rather than writing a value.
///
/// ## Why there is no `@State` behind the knob
///
/// The obvious addition is a local `@State private var isLockOn` kept in step with
/// the view model, and it would quietly undo the whole design.
/// ``AppLockSettingsViewModel/isLockOn`` is written on success and on disable and
/// **never** on cancel — which is precisely what leaves the switch where it was when
/// someone dismisses the Face ID sheet. A local copy would have already moved when
/// the setter ran, so a cancelled arm would leave a switch reading "on" over a lock
/// that is off. The binding's getter reads the view model directly and nothing else
/// holds that value.
///
/// ## Why availability is refreshed twice
///
/// `BiometricAuthenticating.availability` is documented as *not* cached, because the
/// answer genuinely changes while the app runs. The ordinary sequence is: the user
/// taps a disabled toggle, reads "set a passcode in iOS Settings", leaves, sets one,
/// and comes straight back. `.task` covers arriving on the screen; the `.active`
/// scene-phase change covers coming back to it. Without the second one the toggle
/// stays disabled with a reason that is no longer true, and the only way out is to
/// kill the app.
///
/// ## Why the app-switcher cover is a sentence and not a switch
///
/// ``PrivacyCoverView`` is unconditional on purpose — its own documentation puts it
/// as "making the cover conditional would mean the default configuration is the leaky
/// one". iOS photographs the window on the way out whether or not the user armed
/// anything, so a switch here could only ever be a switch for turning a protection
/// off. It is reported as a fact instead.
///
/// ## Known gap: the cover does not extend over a presented sheet
///
/// The copy in ``coverSection`` is scoped to "Baseline's own screens" rather than
/// stating an absolute, because the cover genuinely does not reach everything.
/// ``AppLockGate`` attaches it with `.overlay` on the gate's content, which lives in
/// the presenting view controller's view. A SwiftUI `.sheet` is hosted by a
/// *separately presented* `UIViewController` sitting above that one in the same
/// window — so the overlay renders **underneath** any open sheet, while the
/// app-switcher snapshot photographs the whole window. Someone halfway through the
/// transaction editor who swipes up gets the amount, account, category and note in
/// that snapshot. Every sheet in the app is affected, not just that one.
///
/// The fix is a window-level cover: a `UIWindowSceneDelegate` that adds its own
/// `UIWindow` above `.alert` level on the way out. That is a lifecycle change which
/// cannot be verified without running on a device, so it is **deferred to Phase 2**.
/// Until it lands, do not restore an absolute claim to the copy below — the sentence
/// would be describing protection the app does not have.
///
/// ## What is deliberately absent
///
/// There is no grace-period row. `AppLockController.handleScenePhase(_:)` locks on
/// every `.background`, with no timer and no stored interval behind it, so a "lock
/// after 5 minutes" control would have nothing to write to — and a control that
/// silently does nothing is worse than no control at all.
struct PrivacySettingsView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @State private var viewModel: AppLockSettingsViewModel

    /// - Parameters:
    ///   - environment: Supplies the authenticator. Passed in rather than read from
    ///     the SwiftUI environment because the view model has to exist by the time
    ///     `@State` is seeded, and `@Environment` is not readable from an `init` —
    ///     the same constraint `AccountEditorView` documents.
    ///   - lockController: The app-lock state machine. The only property this screen
    ///     ever writes on it is `isLockEnabled`, and it writes that through the view
    ///     model, never directly.
    init(environment: AppEnvironment, lockController: AppLockController) {
        _viewModel = State(
            initialValue: AppLockSettingsViewModel(
                controller: lockController,
                authenticator: environment.authenticator
            )
        )
    }

    var body: some View {
        // `@Bindable` is how a view derives a binding from an `@Observable` object it
        // does not own. `AppEnvironment.balancesHidden` is the single observable
        // owner of that preference; a second mirror on this screen would be exactly
        // the two-owners bug its documentation describes, where the switch and every
        // amount on the other four tabs disagree until something forces a redraw.
        @Bindable var appEnvironment = appEnvironment

        ZStack {
            Palette.canvas.ignoresSafeArea()
            list(balancesHidden: $appEnvironment.balancesHidden)
        }
        .navigationTitle("Privacy & security")
        .task {
            viewModel.refreshAvailability()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            viewModel.refreshAvailability()
        }
    }

    /// The binding is threaded in rather than re-derived, because `@Bindable` is a
    /// local declaration inside ``body`` and does not exist down here.
    private func list(balancesHidden: Binding<Bool>) -> some View {
        List {
            lockSection
            balancesSection(balancesHidden: balancesHidden)
            coverSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - App lock

    @ViewBuilder
    private var lockSection: some View {
        SwiftUI.Section {
            if let failureMessage = viewModel.failureMessage {
                // Only ever non-nil after a genuine `.failed` outcome. A cancelled
                // arm deliberately leaves this alone, so tapping Cancel on the
                // system sheet produces no red strip — the same rule
                // `LockScreenView` follows, and the single most common mistake in
                // this flow if it is not written down.
                ErrorBanner(message: failureMessage) {
                    viewModel.dismissFailure()
                }
                .settingsRowChrome()
            }

            SettingsToggleRow(
                title: viewModel.toggleTitle,
                footnote: viewModel.footnote,
                isEnabled: viewModel.isToggleEnabled,
                isOn: lockBinding
            )
            .settingsRowChrome()

            SettingsFootnote("Turning it on takes effect the next time you leave Baseline — it won't lock the screen you're standing on.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: "App lock")
                .settingsHeaderChrome()
        }
    }

    /// Arms by asking, disarms by asking nothing.
    ///
    /// The asymmetry is the point. Turning the lock **on** has to be confirmed,
    /// because an accidental arm is discovered at the next launch. Turning it
    /// **off** is not protected, because anyone standing on this screen has already
    /// passed the lock and can read every balance in the app by tapping one tab — a
    /// second proof on the way out would add a sheet, add a failure path, and buy
    /// nothing.
    ///
    /// The `Task` is only on the enabling side: ``AppLockSettingsViewModel/requestEnable()``
    /// awaits the system sheet, while `requestDisable()` is synchronous and must
    /// stay that way, so that switching the lock off from *behind* the lock screen
    /// takes effect in the same turn of the run loop.
    private var lockBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isLockOn },
            set: { isOn in
                if isOn {
                    Task { await viewModel.requestEnable() }
                } else {
                    viewModel.requestDisable()
                }
            }
        )
    }

    // MARK: - On screen

    private func balancesSection(balancesHidden: Binding<Bool>) -> some View {
        SwiftUI.Section {
            SettingsToggleRow(
                title: "Hide balances",
                footnote: "Amounts are replaced with dots until you turn this off. Nothing is hidden from anyone else — it's a mask for over-the-shoulder reading.",
                isOn: balancesHidden
            )
            .settingsRowChrome()

            SettingsFootnote("There's a quicker switch for this in the top corner of the Home screen.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: "On screen")
                .settingsHeaderChrome()
        }
    }

    // MARK: - Always on

    private var coverSection: some View {
        SwiftUI.Section {
            SurfaceCard {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack(spacing: Spacing.m) {
                        SymbolBadge(symbolName: "eye.slash.fill", size: .small)

                        Text("Your screens are covered in the app switcher")
                            .font(Typography.label)
                            .foregroundStyle(Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("Baseline covers its own screens in the app switcher, whether or not the app lock is on. A panel you've slid up over them — adding a transaction, editing a budget — isn't covered yet, so it can still appear in that snapshot.")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    SettingsFootnote("It isn't a setting because iOS photographs the screen on the way out either way — a cover you could switch off would mean the default was the leaky one.")
                }
            }
            .settingsRowChrome()
        } header: {
            SectionHeader(title: "Always on")
                .settingsHeaderChrome()
        }
    }
}

#Preview {
    NavigationStack {
        PrivacySettingsView(
            environment: PreviewSupport.environment,
            lockController: PreviewSupport.lockController
        )
    }
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .preferredColorScheme(.dark)
}
