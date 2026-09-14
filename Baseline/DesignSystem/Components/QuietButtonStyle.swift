import SwiftUI

/// Everything that is not the primary action.
///
/// Three prominences, all teal, none of them amber:
///
/// * `.outlined` -- a hairline-bordered control the same height as a primary
///   button, for the secondary half of a pair.
/// * `.tinted` -- a filled `brandMuted` pill, for repeated inline actions like
///   a filter or a scope change.
/// * `.inline` -- bare text, for the trailing control of a `SectionHeader`.
struct QuietButtonStyle: ButtonStyle {

    enum Prominence {
        case outlined
        case tinted
        case inline
    }

    private let prominence: Prominence
    private let destructive: Bool

    init(prominence: Prominence = .outlined, destructive: Bool = false) {
        self.prominence = prominence
        self.destructive = destructive
    }

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, prominence: prominence, destructive: destructive)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let prominence: Prominence
        let destructive: Bool

        @Environment(\.isEnabled) private var isEnabled

        private var tint: Color {
            destructive ? Palette.negative : Palette.brand
        }

        var body: some View {
            configuration.label
                .font(Typography.label)
                .foregroundStyle(tint)
                .padding(.horizontal, horizontalPadding)
                .frame(minHeight: minHeight)
                .background(background)
                .opacity(isEnabled ? 1.0 : Motion.disabledOpacity)
                .scaleEffect(configuration.isPressed ? Motion.pressedScale : 1.0)
                .animation(Motion.standard, value: configuration.isPressed)
        }

        private var horizontalPadding: CGFloat {
            switch prominence {
            case .outlined: return Spacing.xl
            case .tinted: return Spacing.l
            case .inline: return 0
            }
        }

        private var minHeight: CGFloat {
            switch prominence {
            case .outlined: return Spacing.controlHeight
            case .tinted: return Spacing.rowMinHeight
            case .inline: return 0
            }
        }

        @ViewBuilder
        private var background: some View {
            switch prominence {
            case .outlined:
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: Spacing.hairlineWidth)
            case .tinted:
                Capsule().fill(Palette.brandMuted)
            case .inline:
                Color.clear
            }
        }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        Button("Cancel") {}.buttonStyle(QuietButtonStyle())
        Button("This month") {}.buttonStyle(QuietButtonStyle(prominence: .tinted))
        Button("See all") {}.buttonStyle(QuietButtonStyle(prominence: .inline))
        Button("Delete") {}.buttonStyle(QuietButtonStyle(destructive: true))
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
