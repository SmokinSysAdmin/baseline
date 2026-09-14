import SwiftUI

/// How an amount is coloured.
///
/// Tone is a *presentation* decision, not a domain one -- the caller decides
/// whether a figure is good news.  A refund is positive; the same number in a
/// spending total is not.
enum AmountTone {
    /// Default ink.  Balances, totals, anything neutral.
    case neutral
    /// Money in.  Teal-family mint.
    case positive
    /// Money out, or an overspend.  Red.
    case negative
    /// Approaching a limit.  Amber.
    case caution
    /// De-emphasised: a pending figure, or the smaller half of a pair.
    case muted

    var color: Color {
        switch self {
        case .neutral: return Palette.textPrimary
        case .positive: return Palette.positive
        case .negative: return Palette.negative
        case .caution: return Palette.caution
        case .muted: return Palette.textTertiary
        }
    }
}

/// How large an amount is.
enum AmountEmphasis: Equatable {
    /// The one hero figure on a screen.  Dynamic Type capped.
    case display
    /// A figure in a list column.
    case row
    /// A secondary figure under another one.
    case caption

    var font: Font {
        switch self {
        case .display: return Typography.displayAmount
        case .row: return Typography.numeric
        case .caption: return Typography.numericCaption
        }
    }
}

/// A single already-formatted monetary figure.
///
/// Takes a `String`, not a money type: the design system is deliberately
/// decoupled from the domain layer, so formatting, currency and rounding are
/// all settled before a value reaches this view.
///
/// Always monospaced-digit and always trailing-aligned.  Proportional digits
/// make a ledger column jitter every time a value changes -- the "1"s are
/// narrower than the "8"s -- and that jitter is the single most obvious tell of
/// a hand-rolled finance UI.
struct AmountLabel: View {

    private let text: String
    private let tone: AmountTone
    private let emphasis: AmountEmphasis

    init(text: String, tone: AmountTone = .neutral, emphasis: AmountEmphasis = .row) {
        self.text = text
        self.tone = tone
        self.emphasis = emphasis
    }

    var body: some View {
        Text(text)
            .font(emphasis.font)
            .monospacedDigit()
            .foregroundStyle(tone.color)
            .lineLimit(1)
            .multilineTextAlignment(.trailing)
            .modifier(DisplayTypeSizeCap(isActive: emphasis == .display))
    }
}

/// Applies the hero-balance Dynamic Type cap only where it belongs, so the
/// `.row` and `.caption` emphases keep scaling all the way up.
private struct DisplayTypeSizeCap: ViewModifier {
    let isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content.cappedForDisplayAmount()
        } else {
            content
        }
    }
}

#Preview {
    VStack(alignment: .trailing, spacing: Spacing.m) {
        AmountLabel(text: "$12,480.15", emphasis: .display)
        AmountLabel(text: "+$1,250.00", tone: .positive)
        AmountLabel(text: "-$84.30", tone: .negative)
        AmountLabel(text: "$310.00 left", tone: .caution)
        AmountLabel(text: "pending $19.99", tone: .muted, emphasis: .caption)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
