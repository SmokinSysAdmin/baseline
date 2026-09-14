import SwiftUI

/// The container every piece of content in the app lives in.
///
/// One raised plane, 20pt continuous corners, a hairline border instead of a
/// drop shadow.  The hairline is what gives the dark UI its structure: shadows
/// are close to invisible on a near-black canvas, so the edge has to be drawn.
///
/// Set `accented` to swap the neutral hairline for a thin amber one.  That is
/// the *only* decorative use of amber in the system, and it is for the one card
/// on a screen that wants attention.
struct SurfaceCard<Content: View>: View {

    private let accented: Bool
    private let padding: CGFloat
    private let content: Content

    init(
        accented: Bool = false,
        padding: CGFloat = Spacing.cardPadding,
        @ViewBuilder content: () -> Content
    ) {
        self.accented = accented
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(
                        accented ? Palette.accent : Palette.hairline,
                        lineWidth: Spacing.hairlineWidth
                    )
            }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        SurfaceCard { Text("Neutral card").font(Typography.titleM).foregroundStyle(Palette.textPrimary) }
        SurfaceCard(accented: true) { Text("Accented card").font(Typography.titleM).foregroundStyle(Palette.textPrimary) }
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
