import SwiftUI

/// An amount that can be hidden when privacy mode is on.
///
/// ## How it hides, and why not the obvious ways
///
/// The real figure is still laid out, at full size, with zero opacity.  A
/// sunken capsule carrying dots is drawn over it.  The point of the invisible
/// ghost is that **nothing reflows** when privacy mode is toggled -- the column
/// keeps its width, the card keeps its height, and the toggle reads as a mask
/// dropping over the number rather than as the screen rearranging itself.
///
/// Deliberately **not** `.blur(radius:)`: a blurred large-weight numeral is
/// often still readable, especially a "1" against a "7", which makes it a
/// privacy feature that does not deliver privacy.
///
/// Deliberately **not** `.redacted(reason: .placeholder)`: its appearance is
/// chosen by the framework rather than by us, it varies by OS release, and it
/// is intended for loading states, which is a different meaning.
struct ShieldedAmountLabel: View {

    private let text: String
    private let isShielded: Bool
    private let tone: AmountTone
    private let emphasis: AmountEmphasis

    init(
        text: String,
        isShielded: Bool,
        tone: AmountTone = .neutral,
        emphasis: AmountEmphasis = .display
    ) {
        self.text = text
        self.isShielded = isShielded
        self.tone = tone
        self.emphasis = emphasis
    }

    var body: some View {
        AmountLabel(text: text, tone: tone, emphasis: emphasis)
            .opacity(isShielded ? 0 : 1)
            .overlay { shield }
            .animation(Motion.standard, value: isShielded)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isShielded ? "Balance hidden" : text)
    }

    @ViewBuilder
    private var shield: some View {
        if isShielded {
            Capsule()
                .fill(Palette.surfaceSunken)
                .overlay {
                    Capsule().strokeBorder(Palette.hairline, lineWidth: Spacing.hairlineWidth)
                }
                .overlay {
                    Text(Self.dots)
                        .font(emphasis.font)
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, Spacing.s)
                }
                .accessibilityHidden(true)
        }
    }

    /// Five dots, always.  The capsule is sized by the hidden real value, so
    /// the dot count only has to *fit* -- it must never encode the length of
    /// the amount, or the mask would leak the order of magnitude.
    private static let dots = "•••••"
}

#Preview {
    VStack(alignment: .trailing, spacing: Spacing.xl) {
        ShieldedAmountLabel(text: "$12,480.15", isShielded: true)
        ShieldedAmountLabel(text: "$12,480.15", isShielded: false)
        ShieldedAmountLabel(text: "-$84.30", isShielded: true, tone: .negative, emphasis: .row)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
