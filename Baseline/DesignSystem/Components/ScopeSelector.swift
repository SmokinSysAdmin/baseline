import SwiftUI

/// The time-scope switch that sits under the balance: week / month / year, or
/// whatever titles the caller supplies.
///
/// Takes `[String]` and an index binding rather than a domain enum, so the
/// design system does not need to know what a date scope is.
///
/// ## No sliding pill
///
/// The selected segment's fill appears and disappears with an opacity/colour
/// change; it does not slide between segments.  Sliding would mean
/// `matchedGeometryEffect`, which is banned in this design system -- its failure
/// modes (mismatched namespaces, views vanishing mid-animation) only show up at
/// runtime, and a 0.22s colour change reads as crisp rather than as cheap.
struct ScopeSelector: View {

    private let titles: [String]
    @Binding private var selectedIndex: Int

    init(titles: [String], selectedIndex: Binding<Int>) {
        self.titles = titles
        self._selectedIndex = selectedIndex
    }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(titles.enumerated()), id: \.offset) { pair in
                segment(title: pair.element, index: pair.offset)
            }
        }
        .padding(Spacing.xs)
        .background(Palette.surfaceSunken)
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(Palette.hairline, lineWidth: Spacing.hairlineWidth)
        }
        .animation(Motion.standard, value: selectedIndex)
    }

    private func segment(title: String, index: Int) -> some View {
        let isSelected = index == selectedIndex
        var traits: AccessibilityTraits = [.isButton]
        if isSelected {
            traits.insert(.isSelected)
        }

        return Button {
            selectedIndex = index
        } label: {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(isSelected ? Palette.textPrimary : Palette.textTertiary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: Spacing.rowMinHeight - Spacing.s)
                .background(isSelected ? Palette.brandMuted : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(traits)
    }
}

#Preview {
    ScopeSelector(titles: ["Week", "Month", "Year"], selectedIndex: .constant(1))
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
        .preferredColorScheme(.dark)
}
