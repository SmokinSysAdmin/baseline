import SwiftUI

/// The heading above a group of content.
///
/// A short teal rule to the left of the title does the work that an uppercase
/// tracked-out label would do in a light-minimalist app -- it marks a boundary
/// without adding another type size to the system.  The optional trailing
/// control is the one place a section is allowed to offer an action, and it is
/// quiet teal, never amber.
struct SectionHeader: View {

    private let title: String
    private let subtitle: String?
    private let trailingTitle: String?
    private let onTrailingTap: (() -> Void)?

    init(
        title: String,
        subtitle: String? = nil,
        trailingTitle: String? = nil,
        onTrailingTap: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailingTitle = trailingTitle
        self.onTrailingTap = onTrailingTap
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            // A shape has no text baseline, so this HStack aligns to the top
            // and the rule is nudged down by hand rather than relying on
            // `.firstTextBaseline`, which would fall back to the container's
            // bottom edge here.
            Capsule()
                .fill(Palette.brand)
                .frame(width: 3, height: 16)
                .padding(.top, Spacing.hair)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(title)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                if let subtitle {
                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                }
            }

            Spacer(minLength: Spacing.s)

            if let trailingTitle {
                Button(trailingTitle) {
                    onTrailingTap?()
                }
                .buttonStyle(QuietButtonStyle(prominence: .inline))
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.xl) {
        SectionHeader(title: "This month")
        SectionHeader(title: "Recent activity", subtitle: "Last 7 days", trailingTitle: "See all")
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
