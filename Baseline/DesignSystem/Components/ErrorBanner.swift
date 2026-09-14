import SwiftUI

/// How an inline message is coloured.
enum BannerTone {
    /// Something failed.  Red.
    case failure
    /// Something needs attention but nothing is broken.  Amber.
    case caution
    /// Neutral information.  Teal.
    case info

    var tint: Color {
        switch self {
        case .failure: return Palette.negative
        case .caution: return Palette.caution
        case .info: return Palette.brand
        }
    }

    var symbolName: String {
        switch self {
        case .failure: return "exclamationmark.triangle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

/// An inline message strip, placed above the content it concerns.
///
/// Inline rather than an alert, deliberately: a modal alert interrupts a task
/// to report something the user usually cannot act on, and a banner that sits
/// where the problem is can be read and dismissed without losing the thread of
/// what they were doing.
///
/// The fill is the tint at low opacity with a matching hairline, which keeps
/// the strip legible on a dark canvas without turning a quarter of the screen
/// into a saturated block of red.
struct ErrorBanner: View {

    private let message: String
    private let tone: BannerTone
    private let onDismiss: (() -> Void)?

    init(message: String, tone: BannerTone = .failure, onDismiss: (() -> Void)? = nil) {
        self.message = message
        self.tone = tone
        self.onDismiss = onDismiss
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: IconCatalog.resolved(tone.symbolName))
                .font(Typography.label)
                .foregroundStyle(tone.tint)
                .accessibilityHidden(true)

            Text(message)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: IconCatalog.resolved("xmark"))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .frame(width: Spacing.xl, height: Spacing.xl)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(Spacing.l)
        .background(tone.tint.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(tone.tint.opacity(0.45), lineWidth: Spacing.hairlineWidth)
        }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        ErrorBanner(message: "Couldn't save that transaction. Try again.", onDismiss: {})
        ErrorBanner(message: "You've used 92% of the Groceries budget.", tone: .caution)
        ErrorBanner(message: "Recurring items are added on the first of each month.", tone: .info)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
