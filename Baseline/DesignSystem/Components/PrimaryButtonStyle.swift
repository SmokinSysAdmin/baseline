import SwiftUI

/// The app's single primary action style: a filled amber control with dark ink
/// on top.
///
/// There should be at most one of these visible at a time.  Amber is the app's
/// only saturated warm colour, so a screen with two amber buttons has no
/// primary action -- it has two competing ones.
///
/// The label colour is `Palette.onAccent`, which is fixed dark ink in both
/// colour schemes.  A scheme-aware label would flip to near-white in light
/// mode, where the amber fill is still mid-tone gold, and fail contrast.
struct PrimaryButtonStyle: ButtonStyle {

    /// Fills the available width.  `false` gives a hugging pill, for use inside
    /// a card or a toolbar row.
    private let expands: Bool

    init(expands: Bool = true) {
        self.expands = expands
    }

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, expands: expands)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let expands: Bool

        /// Read through a nested view because `makeBody` itself is not a view
        /// body and cannot observe the environment.
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(Typography.label)
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, Spacing.xl)
                .frame(maxWidth: expands ? .infinity : nil, minHeight: Spacing.controlHeight)
                .background(Palette.accent)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .opacity(isEnabled ? 1.0 : Motion.disabledOpacity)
                .scaleEffect(configuration.isPressed ? Motion.pressedScale : 1.0)
                .animation(Motion.standard, value: configuration.isPressed)
        }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        Button("Add transaction") {}.buttonStyle(PrimaryButtonStyle())
        Button("Save") {}.buttonStyle(PrimaryButtonStyle(expands: false))
        Button("Unavailable") {}.buttonStyle(PrimaryButtonStyle()).disabled(true)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
