import SwiftUI

/// A small pill naming a category, an account or a filter.
///
/// Tinted fill at low opacity with the tint itself as the label colour, so a
/// row of tags reads as a set of related things rather than as a row of buttons.
/// Selected tags fill solid; that is the only state change, because a tag is
/// information first and a control second.
///
/// Named `CategoryTag` rather than `Category*` -- a bare `Category` collides
/// with framework types and is banned project-wide.
struct CategoryTag: View {

    private let title: String
    private let symbolName: String?
    private let tint: Color
    private let isSelected: Bool

    init(
        title: String,
        symbolName: String? = nil,
        tint: Color = Palette.brand,
        isSelected: Bool = false
    ) {
        self.title = title
        self.symbolName = symbolName
        self.tint = tint
        self.isSelected = isSelected
    }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if let symbolName {
                Image(systemName: IconCatalog.resolved(symbolName))
                    .font(Typography.caption)
            }
            Text(title)
                .font(Typography.label)
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? Palette.surfaceSunken : tint)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .background(isSelected ? tint : tint.opacity(0.14))
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(tint.opacity(isSelected ? 0 : 0.35), lineWidth: Spacing.hairlineWidth)
        }
        .animation(Motion.standard, value: isSelected)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.m) {
        CategoryTag(title: "Groceries", symbolName: "cart.fill")
        CategoryTag(title: "Rent", symbolName: "house.fill", tint: Palette.caution)
        CategoryTag(title: "Salary", symbolName: "briefcase.fill", tint: Palette.positive, isSelected: true)
        CategoryTag(title: "Uncategorised")
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
