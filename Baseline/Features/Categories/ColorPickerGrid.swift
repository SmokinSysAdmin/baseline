import SwiftUI

/// A fixed grid of colour swatches, and the only way to choose a colour in this
/// app.
///
/// ## Why not SwiftUI's `ColorPicker`
/// Three concrete reasons, in order of how much they would cost:
///
/// 1. **Contrast.** Every surface in this app is near-black ink. A user who picks
///    `#0B0F10` from a colour wheel gets a badge that is invisible, and a user who
///    picks pure `#FFFF00` gets one that glares. The swatches below are drawn from
///    the design system's own hues, so every possible choice is legible on
///    `Palette.surfaceRaised` and looks like it belongs to the app.
/// 2. **Validation.** `AccountDraftValidator` and `CategoryDraftValidator` require
///    a `#RRGGBB` or `#RRGGBBAA` string, and a persisted colour has to survive the
///    round trip through `HexColor` unchanged. A fixed list of strings is
///    trivially valid; a value converted out of a `Color` — an opaque, lazily
///    resolved, colour-space-dependent box — is not something this project can
///    verify without a simulator to look at.
/// 3. **Identity.** Twelve colours that recur across every account and category
///    read as a considered palette. Sixteen million read as a settings screen.
///
/// ## Why the hex strings live here and reference `BrandHues`
/// `Palette` is the only colour layer a view may normally touch, and raw hex in a
/// view is banned. This is the documented exception: the value being chosen is a
/// *string that gets persisted*, not a colour being drawn, so it cannot be a
/// `Color` token. Referencing `BrandHues` constants rather than typing hex
/// literals keeps the swatches tied to the same pigments the rest of the system
/// uses — a palette revision changes one file and these swatches follow.
struct ColorPickerGrid: View {

    /// The complete, closed set of colours a user may choose from.
    ///
    /// Ordered as three runs of four — brand teals, warm accents, then status and
    /// neutral hues — so the grid reads as grouped even without headings.
    static let swatchHexes: [String] = [
        BrandHues.teal700,
        BrandHues.teal600,
        BrandHues.teal400,
        BrandHues.teal200,
        BrandHues.amber600,
        BrandHues.amber500,
        BrandHues.amber400,
        BrandHues.cautionDark,
        BrandHues.positiveDark,
        BrandHues.negativeDark,
        BrandHues.ink600,
        BrandHues.ink400
    ]

    /// The swatch a new record starts on, non-optional so no caller has to unwrap
    /// a list that is a compile-time constant.
    static let defaultSwatchHex: String = BrandHues.teal700

    @Binding private var selectionHex: String

    private let title: String

    /// - Parameters:
    ///   - selectionHex: The chosen colour, as a `#RRGGBB` string. Written
    ///     directly, so the owning draft stays the single source of truth.
    ///   - title: Overridable only so a future screen can label it differently;
    ///     every current caller uses the default.
    init(selectionHex: Binding<String>, title: String = "Colour") {
        self._selectionHex = selectionHex
        self.title = title
    }

    /// Fixed four-column layout rather than `.adaptive`: twelve swatches in three
    /// tidy rows is the point of the design, and an adaptive grid would reflow to
    /// five-and-two on a wider phone for no gain.
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: Spacing.m),
        count: 4
    )

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            LazyVGrid(columns: columns, spacing: Spacing.m) {
                ForEach(offeredHexes, id: \.self) { hex in
                    swatch(hex)
                }
            }
        }
    }

    /// The palette, plus the current value when it is not in the palette.
    ///
    /// A record created before a palette revision — or seeded with
    /// `CategoryMapper.uncategorizedColorHex` — carries a colour that is not on
    /// this list. Prepending it means the grid shows the user what their category
    /// is *currently* set to instead of showing nothing selected, which reads as
    /// "no colour chosen" and invites an accidental change. Unparseable values are
    /// not prepended: there is nothing to draw.
    private var offeredHexes: [String] {
        guard !Self.swatchHexes.contains(selectionHex),
              HexColor.components(selectionHex) != nil
        else {
            return Self.swatchHexes
        }
        return [selectionHex] + Self.swatchHexes
    }

    private func swatch(_ hex: String) -> some View {
        let isSelected = hex == selectionHex

        return Button {
            selectionHex = hex
        } label: {
            RoundedRectangle(cornerRadius: Radius.badge, style: .continuous)
                .fill(Color.fromHex(hex))
                .frame(height: Spacing.badgeSide)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.badge, style: .continuous)
                        // Selection is a ring rather than a glyph on the swatch:
                        // a checkmark needs a colour, and no single ink is legible
                        // on both the palest teal and the darkest neutral here.
                        .strokeBorder(
                            isSelected ? Palette.textPrimary : Palette.hairline,
                            lineWidth: isSelected ? Spacing.hairlineWidth * 3 : Spacing.hairlineWidth
                        )
                }
                .animation(Motion.standard, value: isSelected)
        }
        .buttonStyle(.plain)
        // The hex string is useless to a screen reader, and the swatch order is
        // the only other thing that identifies one, so the label is positional.
        .accessibilityLabel(swatchLabel(for: hex))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    private func swatchLabel(for hex: String) -> String {
        guard let index = offeredHexes.firstIndex(of: hex) else { return "Colour" }
        return "Colour \(index + 1) of \(offeredHexes.count)"
    }
}

#Preview {
    ColorPickerGrid(selectionHex: .constant(BrandHues.amber500))
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.canvas)
        .preferredColorScheme(.dark)
}
