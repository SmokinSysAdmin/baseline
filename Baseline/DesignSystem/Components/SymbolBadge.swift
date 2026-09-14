import SwiftUI

/// A rounded, tinted square holding one SF Symbol.
///
/// Used as the leading element of every transaction row, account row and
/// category row, so it is the most repeated shape in the app -- which is why it
/// is a soft square rather than a circle.  Circles read as avatars; a rounded
/// square echoes the 20pt cards and keeps the rows feeling like one family.
///
/// The tint is used at low opacity for the fill and at full strength for the
/// glyph, so a row can carry a category's colour without shouting.
///
/// Symbol names pass through `IconCatalog.resolved(_:)`.  An unknown name draws
/// a visible question mark instead of an invisible blank rectangle, which is
/// what `Image(systemName:)` does on its own -- at runtime, with no build error.
struct SymbolBadge: View {

    enum BadgeSize {
        case small
        case regular
        case large

        var side: CGFloat {
            switch self {
            case .small: return 28
            case .regular: return Spacing.badgeSide
            case .large: return 52
            }
        }

        var font: Font {
            switch self {
            case .small: return Typography.caption
            case .regular: return Typography.label
            case .large: return Typography.titleL
            }
        }

        var radius: CGFloat {
            switch self {
            case .small: return Radius.tight
            case .regular: return Radius.badge
            case .large: return Radius.card
            }
        }
    }

    private let symbolName: String
    private let tint: Color
    private let size: BadgeSize

    init(symbolName: String, tint: Color = Palette.brand, size: BadgeSize = .regular) {
        self.symbolName = symbolName
        self.tint = tint
        self.size = size
    }

    var body: some View {
        Image(systemName: IconCatalog.resolved(symbolName))
            .font(size.font)
            .foregroundStyle(tint)
            .frame(width: size.side, height: size.side)
            .background(tint.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: Spacing.l) {
        SymbolBadge(symbolName: "cart.fill", size: .small)
        SymbolBadge(symbolName: "fuelpump.fill")
        SymbolBadge(symbolName: "briefcase.fill", tint: Palette.positive, size: .large)
        SymbolBadge(symbolName: "not.a.real.symbol", tint: Palette.caution)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
