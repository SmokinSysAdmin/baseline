import SwiftUI

/// One switch with a sentence under it.
///
/// ## Why the title and the footnote arrive as finished strings
///
/// The obvious API is `disabledReason: String?` plus `inFlightTitle: String?`, with
/// this view deciding which to show. It is the wrong shape, and
/// ``AppLockSettingsViewModel`` is the reason: it already publishes
/// ``AppLockSettingsViewModel/toggleTitle`` (which becomes "Waiting for you…" while
/// an attempt is in flight) and ``AppLockSettingsViewModel/footnote`` (which becomes
/// the unavailability reason when the device cannot satisfy the lock). Those two
/// properties are covered by tests. Re-deriving the same two choices here would put
/// the policy in two places — one tested, one not — and the untested copy is the one
/// the user would actually read.
///
/// So this view renders what it is given and decides nothing. The caller that has a
/// view model hands over the view model's strings; the caller that does not (the
/// hide-balances row) hands over literals.
///
/// ## Why an unavailable row is not hidden
///
/// A control that vanishes when it cannot be used leaves the user with no way to
/// find out *why* — and "why is there no app lock in this app?" is a question with
/// an answer the device already knows. Disabled, with the reason underneath it, is
/// the only version that teaches anything.
///
/// ## Why only the `Toggle` is disabled, never the whole row
///
/// `.disabled(_:)` dims everything it is applied to. Applied to the enclosing
/// `VStack` it would fade the footnote as well — greying out the sentence that
/// explains the greying out. The switch takes the modifier; the explanation keeps
/// its contrast.
struct SettingsToggleRow: View {

    private let title: String
    private let footnote: String?
    private let isEnabled: Bool
    @Binding private var isOn: Bool

    /// - Parameters:
    ///   - title: The label beside the switch, already resolved — including any
    ///     in-flight wording.
    ///   - footnote: What the switch does, or why it cannot be used. Already
    ///     resolved, for the reason in the type's note.
    ///   - isEnabled: `false` dims and disables the switch only.
    ///   - isOn: The switch's position. For a flow that must confirm before it
    ///     persists, this is a hand-built `Binding` whose setter starts the flow —
    ///     see ``PrivacySettingsView``.
    init(
        title: String,
        footnote: String? = nil,
        isEnabled: Bool = true,
        isOn: Binding<Bool>
    ) {
        self.title = title
        self.footnote = footnote
        self.isEnabled = isEnabled
        self._isOn = isOn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle(isOn: $isOn) {
                Text(title)
                    .font(Typography.label)
                    .foregroundStyle(isEnabled ? Palette.textPrimary : Palette.textTertiary)
                    // The title is a whole clause ("Require Face ID to open
                    // Baseline"), not a word, so it has to be allowed to wrap.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Teal, because the system default is the platform blue and this app
            // does not use blue anywhere else — a stock switch is the single
            // loudest thing on a dark teal screen.
            .tint(Palette.brand)
            .disabled(!isEnabled)

            if let footnote {
                SettingsFootnote(footnote)
            }
        }
        .frame(minHeight: Spacing.rowMinHeight)
    }
}

#Preview {
    List {
        SwiftUI.Section {
            SettingsToggleRow(
                title: "Require Face ID to open Baseline",
                footnote: "Baseline asks for Face ID when you open it after it's been away.",
                isOn: .constant(true)
            )
            .settingsRowChrome()

            SettingsToggleRow(
                title: "Waiting for you…",
                footnote: "Baseline asks for Face ID when you open it after it's been away.",
                isOn: .constant(false)
            )
            .settingsRowChrome()

            SettingsToggleRow(
                title: "Require your passcode to open Baseline",
                footnote: "Set a passcode in iOS Settings to use the app lock.",
                isEnabled: false,
                isOn: .constant(false)
            )
            .settingsRowChrome()

            SettingsToggleRow(
                title: "Hide balances",
                footnote: "Amounts are replaced with dots until you turn this off.",
                isOn: .constant(true)
            )
            .settingsRowChrome()
        } header: {
            SectionHeader(title: "App lock")
                .settingsHeaderChrome()
        }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
